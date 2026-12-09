import { LightningElement } from 'lwc';
import { loadScript } from 'lightning/platformResourceLoader';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import PDFJS_WORKER from '@salesforce/resourceUrl/pdfjsWorker';
import PDFJS_LIB from '@salesforce/resourceUrl/pdfjs';
import MAMMOTH_LIB from '@salesforce/resourceUrl/mammoth';

export default class ResumeJdExtractor extends LightningElement {
    resumeFileName = '';
    resumeText = '';
    resumeCharCount = 0;

    jdFileName = '';
    jdText = '';
    jdCharCount = 0;

    isLoading = false;
    libsLoaded = false;
    libsError = '';

    connectedCallback() {
        this.loadParserLibraries();
    }

    async loadParserLibraries() {
        try {
            await loadScript(this, PDFJS_WORKER);
            await loadScript(this, PDFJS_LIB);
            await loadScript(this, MAMMOTH_LIB);
            const pdfjsLib = window.pdfjsLib || globalThis.pdfjsLib;
            const pdfjsWorker = window.pdfjsWorker || globalThis.pdfjsWorker;
            if (pdfjsWorker && !globalThis.pdfjsWorker) {
                globalThis.pdfjsWorker = pdfjsWorker;
            }
            if (pdfjsLib?.GlobalWorkerOptions) {
                pdfjsLib.GlobalWorkerOptions.workerSrc = PDFJS_WORKER;
            }
            this.libsLoaded = true;
        } catch (error) {
            const msg = this.formatError(error, 'Unable to load PDF.js / Mammoth.js static resources.');
            console.error('Failed to load parser libraries:', msg);
            this.libsError = msg;
        }
    }

    get isInputDisabled() {
        return !this.libsLoaded || this.isLoading;
    }

    async handleResumeFileChange(event) {
        await this.processFileUpload(event, 'resume');
    }

    async handleJdFileChange(event) {
        await this.processFileUpload(event, 'jd');
    }

    async processFileUpload(event, target) {
        const file = event.target.files?.[0];
        if (!file) return;

        const isResume = target === 'resume';
        const label = isResume ? 'Resume' : 'JD';
        this.isLoading = true;

        try {
            const text = await this.extractFileText(file);
            if (isResume) {
                this.resumeFileName = file.name;
                this.resumeText = text;
                this.resumeCharCount = text.length;
            } else {
                this.jdFileName = file.name;
                this.jdText = text;
                this.jdCharCount = text.length;
            }
            console.log(`=== Extracted ${label} (${file.name}, ${text.length} chars) ===`);
            console.log(text);
            this.showToast('Success', `Extracted ${text.length} characters from ${label}.`, 'success');
        } catch (error) {
            const msg = this.formatError(error, `Failed to parse ${label} file.`);
            console.error(`Failed to parse ${label} file:`, msg);
            if (isResume) {
                this.resumeFileName = '';
                this.resumeText = '';
                this.resumeCharCount = 0;
            } else {
                this.jdFileName = '';
                this.jdText = '';
                this.jdCharCount = 0;
            }
            this.showToast('Error', msg, 'error', 'sticky');
        } finally {
            this.isLoading = false;
        }
    }

    async handleCopyResume() {
        await this.copyToClipboard(this.resumeText, 'Resume');
    }

    async handleCopyJd() {
        await this.copyToClipboard(this.jdText, 'JD');
    }

    async copyToClipboard(text, label) {
        if (!text) return;
        try {
            await navigator.clipboard.writeText(text);
            this.showToast('Copied', `${label} text copied to clipboard.`, 'success');
        } catch (error) {
            this.showToast('Error', `Unable to copy ${label} text to clipboard.`, 'error');
        }
    }

    async extractFileText(file) {
        const ext = file.name.split('.').pop().toLowerCase();
        const arrayBuffer = await file.arrayBuffer();
        let text = '';

        if (ext === 'pdf') {
            const pdfState = { stage: 'initializing' };
            text = await this.withTimeout(
                this.extractTextFromPdf(arrayBuffer, pdfState),
                30000,
                () => `PDF text extraction timed out at stage: ${pdfState.stage}.`
            );
        } else if (ext === 'docx') {
            text = await this.withTimeout(
                this.extractTextFromDocx(arrayBuffer),
                30000,
                () => 'DOCX text extraction timed out.'
            );
        } else {
            throw new Error('Unsupported file type. Please upload a .pdf or .docx file.');
        }

        if (!text || !text.trim()) {
            throw new Error(
                'No readable text found in the uploaded file. Please upload a text-based PDF or a .docx file.'
            );
        }
        return text.trim();
    }

    withTimeout(promise, timeoutMs, timeoutMessageOrFn) {
        let timeoutId;
        const timeoutPromise = new Promise((_, reject) => {
            timeoutId = setTimeout(() => {
                const msg =
                    typeof timeoutMessageOrFn === 'function'
                        ? timeoutMessageOrFn()
                        : timeoutMessageOrFn;
                reject(new Error(msg));
            }, timeoutMs);
        });
        return Promise.race([promise, timeoutPromise]).finally(() => {
            clearTimeout(timeoutId);
        });
    }

    async extractTextFromPdf(arrayBuffer, pdfState = {}) {
        const pdfjsLib = window.pdfjsLib || globalThis.pdfjsLib;
        if (!pdfjsLib) {
            throw new Error('PDF.js library is not initialized.');
        }

        if (pdfjsLib.GlobalWorkerOptions && !pdfjsLib.GlobalWorkerOptions.workerSrc) {
            pdfjsLib.GlobalWorkerOptions.workerSrc = PDFJS_WORKER;
        }

        pdfState.stage = 'getDocument';
        const loadingTask = pdfjsLib.getDocument({
            data: new Uint8Array(arrayBuffer.slice(0)),
            disableWorker: true,
            isEvalSupported: false,
            disableFontFace: true
        });
        pdfState.stage = 'loadingTask.promise';
        const pdf = await loadingTask.promise;

        try {
            const pageTexts = [];
            for (let pageNum = 1; pageNum <= pdf.numPages; pageNum++) {
                pdfState.stage = `getPage(${pageNum}/${pdf.numPages})`;
                const page = await pdf.getPage(pageNum);
                pdfState.stage = `getTextContent(${pageNum}/${pdf.numPages})`;
                const content = await page.getTextContent();
                const items = content?.items || [];
                const textFromItems = items.map(item => item.str || '').join(' ').trim();
                if (textFromItems) {
                    pageTexts.push(textFromItems);
                } else {
                    pdfState.stage = `getOperatorList(${pageNum}/${pdf.numPages})`;
                    const opList = await page.getOperatorList();
                    const textFromOps = this.extractTextFromOperatorList(opList);
                    if (textFromOps) {
                        pageTexts.push(textFromOps);
                    }
                }
            }
            return pageTexts.join('\n').trim();
        } finally {
            if (typeof pdf?.destroy === 'function') {
                await pdf.destroy();
            } else if (typeof loadingTask?.destroy === 'function') {
                await loadingTask.destroy();
            }
        }
    }

    extractTextFromOperatorList(opList) {
        const fnArray = opList?.fnArray || [];
        const argsArray = opList?.argsArray || [];
        const parts = [];
        let currentLine = '';

        for (let i = 0; i < fnArray.length; i++) {
            const fn = fnArray[i];
            const args = argsArray[i];
            // 44: showText, 45: showSpacedText, 46: nextLineShowText, 47: nextLineSetSpacingShowText
            if (fn === 44 || fn === 45 || fn === 46 || fn === 47) {
                if (fn === 46 || fn === 47) {
                    if (currentLine.trim()) {
                        parts.push(currentLine.trim());
                    }
                    currentLine = '';
                }
                const glyphs = fn === 47 ? args?.[2] : args?.[0];
                if (Array.isArray(glyphs)) {
                    for (const glyph of glyphs) {
                        if (typeof glyph === 'object' && glyph !== null && glyph.unicode) {
                            currentLine += glyph.unicode;
                        } else if (typeof glyph === 'number' && glyph < -100) {
                            currentLine += ' ';
                        }
                    }
                }
            } else if (fn === 40 || fn === 41 || fn === 42 || fn === 43 || fn === 32) {
                // 40: moveText, 41: setLeadingMoveText, 42: setTextMatrix, 43: nextLine, 32: endText
                if (currentLine.trim()) {
                    parts.push(currentLine.trim());
                    currentLine = '';
                }
            }
        }
        if (currentLine.trim()) {
            parts.push(currentLine.trim());
        }
        return parts.join(' ').trim();
    }

    async extractTextFromDocx(arrayBuffer) {
        const mammoth = window.mammoth || globalThis.mammoth;
        if (!mammoth) {
            throw new Error('Mammoth.js library is not initialized.');
        }
        const result = await mammoth.extractRawText({ arrayBuffer });
        return result.value || '';
    }

    formatError(error, fallback) {
        if (!error) return fallback;
        if (typeof error === 'string') return error;
        const parts = [];
        if (error.name) parts.push(error.name);
        if (error.message) parts.push(error.message);
        if (error.details) parts.push(`Details: ${error.details}`);
        if (parts.length > 0) return parts.join(': ');
        try {
            const props = Object.getOwnPropertyNames(error);
            if (props.length > 0) {
                return JSON.stringify(error, props);
            }
        } catch (e) {
            // ignore serialization failure
        }
        return String(error) || fallback;
    }

    showToast(title, message, variant, mode = 'dismissible') {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant, mode }));
    }
}