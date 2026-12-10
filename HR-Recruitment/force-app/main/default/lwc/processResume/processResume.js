import { LightningElement, track, wire } from 'lwc';
import { loadScript } from 'lightning/platformResourceLoader';
import createCandidateWithFile from '@salesforce/apex/ProcessResumeController.createCandidateWithFile';
import getResumeFile from '@salesforce/apex/ProcessResumeController.getResumeFile';
import getTechnologyNames from '@salesforce/apex/ProcessResumeController.getTechnologyNames';
import getJobDescriptions from '@salesforce/apex/ProcessResumeController.getJobDescriptions';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';

// Static resources (see setup guide)
import PDFJS from '@salesforce/resourceUrl/pdfjs';              // pdf.min.js
import PDFJS_WORKER from '@salesforce/resourceUrl/pdfjsWorker'; // pdf.worker.min.js
import MAMMOTH from '@salesforce/resourceUrl/mammoth';          // mammoth.browser.min.js

export default class ProcessResume extends LightningElement {
    @track isLoading = false;
    @track technologyOptions = [];
    @track filteredJdOptions = [];
    @track jdOptions = [];
    @track selectedTechnology;
    selectedJd = '';
    enableEmail = true;
    candidateId = '';

    librariesPromise;

    @wire(getJobDescriptions)
    wiredJDs({ error, data }) {
        if (data) {
            console.log('data***', data);
            this.jdOptions = data.map(jd => ({
                label: jd.Name,
                value: jd.Id,
                accId: jd.Techwize_HR360__Technology__c
            }));
            this.filteredJdOptions = [{ label: 'Select Job Description', value: 'None' }, ...this.jdOptions];
        } else if (error) {
            console.error('Error fetching JDs:', error);
        }
    }

    @wire(getTechnologyNames)
    wiredTechnologies({ error, data }) {
        if (data) {
            console.log('::: data :::', data);
            this.technologyOptions = [{ label: 'Select Technology Name', value: 'None' }];
            data.forEach(tech => {
                this.technologyOptions.push({
                    label: tech.Name,
                    value: tech.Id
                });
            });
        } else if (error) {
            console.error('Error fetching technologies:', error);
        }
    }

    // Load pdf.js + mammoth.js once, in the background, as soon as the component renders
    renderedCallback() {
        this.ensureLibraries().catch(error => {
            console.error('Library load error:', error);
        });
    }

    ensureLibraries() {
        if (!this.librariesPromise) {
            this.librariesPromise = Promise.all([
                loadScript(this, PDFJS),
                loadScript(this, MAMMOTH)
            ]).then(() => {
                const pdfjsLib = this.getPdfLib();
                if (pdfjsLib) {
                    pdfjsLib.GlobalWorkerOptions.workerSrc = PDFJS_WORKER;
                }
            }).catch(error => {
                this.librariesPromise = null; // allow retry
                throw error;
            });
        }
        return this.librariesPromise;
    }

    getPdfLib() {
        return window.pdfjsLib || window['pdfjs-dist/build/pdf'];
    }

    // Handle change event
    handleTechnologyChange(event) {
        this.selectedTechnology = event.detail.value;
        console.log(':: this.selectedTechnology :: ' + this.selectedTechnology);
        if (this.selectedTechnology) {
            const filtered = this.jdOptions.filter(
                jd => jd.accId === this.selectedTechnology
            );
            this.filteredJdOptions = [{ label: 'Select Job Description', value: 'None' }, ...filtered];

        } else {
            this.filteredJdOptions = [{ label: 'Select Job Description', value: 'None' }, ...this.jdOptions];
        }
        console.log(':: this.filteredJdOptions :: ' + JSON.stringify(this.filteredJdOptions));
        this.disableJdDropdown = (this.selectedTechnology == 'None');
    }

    disableJdDropdown = true;

    handleJdChange(event) {
        this.selectedJd = event.detail.value;
    }

    // Upload File -> extract text in browser -> Generate Question
    async handleFileUpload(event) {
        // Validate that technology is selected before processing file
        if (!this.selectedTechnology || this.selectedTechnology === '') {
            this.showToast(
                'Required Field Missing',
                'Please select a Technology Name before uploading the file.',
                'error'
            );
            // Reset the file upload component
            this.template.querySelector('lightning-file-upload').value = null;
            return;
        }

        if (event.detail.files.length > 0) {
            const uploadedFile = event.detail.files[0];
            this.isLoading = true;

            try {
                const selectedTechnology = this.technologyOptions.find(acc => acc.value === this.selectedTechnology)?.label;

                // 1. Make sure pdf.js / mammoth.js are loaded
                await this.ensureLibraries();

                // 2. Get the uploaded file bytes and extract text in the browser
                const resumeText = await this.extractResumeText(uploadedFile.documentId);

                // 3. Create candidate + generate questions (text is passed from the browser)
                const result = await createCandidateWithFile({
                    fileId: uploadedFile.documentId,
                    resumeText: resumeText,
                    selectedTechnology: selectedTechnology,
                    jdId: this.selectedJd
                });

                console.log('result ***', result);
                if (result.status === 'success') {
                    this.enableEmail = false;
                    this.candidateId = result.candidateId;
                    this.showToast('Success', 'Resume uploaded and questions saved successfully!', 'success');
                }
            } catch (error) {
                console.error('Error:', error);
                const message = error?.body?.message || error?.message || 'An unknown error occurred.';
                const isAiMismatch = message.startsWith('AI_MISMATCH::');
                const displayMessage = isAiMismatch ? message.replace('AI_MISMATCH::', '') : message;

                this.showToast(
                    'Error',
                    isAiMismatch ? 'Questions cannot be generated because: ' + displayMessage : displayMessage,
                    'error',
                    'sticky'
                );
            } finally {
                this.isLoading = false;
            }
        }
    }

    // ---- Text extraction -------------------------------------------------

    async extractResumeText(documentId) {
        const file = await getResumeFile({ fileId: documentId });
        const bytes = this.base64ToBytes(file.base64);

        let text;
        if (file.extension === 'pdf') {
            text = await this.extractTextFromPdf(bytes);
        } else if (file.extension === 'docx') {
            text = await this.extractTextFromDocx(bytes);
        } else if (file.extension === 'doc') {
            throw new Error('Old .doc files are not supported. Please save the resume as .docx or .pdf and upload again.');
        } else {
            throw new Error('Unsupported file type. Please upload a PDF or DOCX file.');
        }

        text = (text || '').replace(/\u00A0/g, ' ').replace(/[ \t]+/g, ' ').trim();
        if (!text) {
            throw new Error('No readable text found in the resume. If it is a scanned/image PDF, please upload a text-based PDF or DOCX.');
        }
        return text;
    }

    base64ToBytes(base64) {
        const binary = atob(base64);
        const bytes = new Uint8Array(binary.length);
        for (let i = 0; i < binary.length; i++) {
            bytes[i] = binary.charCodeAt(i);
        }
        return bytes;
    }

    async extractTextFromPdf(bytes) {
        const pdfjsLib = this.getPdfLib();
        if (!pdfjsLib) {
            throw new Error('PDF reader library failed to load. Please refresh and try again.');
        }
        const pdf = await pdfjsLib.getDocument({ data: bytes }).promise;
        let fullText = '';
        for (let pageNo = 1; pageNo <= pdf.numPages; pageNo++) {
            const page = await pdf.getPage(pageNo);
            const content = await page.getTextContent();
            fullText += content.items
                .map(item => item.str + (item.hasEOL ? '\n' : ' '))
                .join('') + '\n';
        }
        return fullText;
    }

    async extractTextFromDocx(bytes) {
        if (!window.mammoth) {
            throw new Error('Word reader library failed to load. Please refresh and try again.');
        }
        const result = await window.mammoth.extractRawText({ arrayBuffer: bytes.buffer });
        return result.value;
    }

    showToast(title, message, variant, mode = 'dismissible') {
        this.dispatchEvent(new ShowToastEvent({
            title,
            message,
            variant,
            mode
        }));
    }
}