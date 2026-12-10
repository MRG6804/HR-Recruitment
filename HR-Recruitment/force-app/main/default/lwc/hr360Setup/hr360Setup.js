import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import getSetup from '@salesforce/apex/HR360SetupController.getSetup';
import saveAiConfig from '@salesforce/apex/HR360SetupController.saveAiConfig';
import saveSiteConfig from '@salesforce/apex/HR360SetupController.saveSiteConfig';

const MIN_KEY_LENGTH = 10;

function reduceError(error) {
    if (!error) return 'Unknown error.';
    if (Array.isArray(error.body)) return error.body.map((e) => e.message).join(', ');
    if (error.body && typeof error.body.message === 'string') return error.body.message;
    return error.message || 'Unknown error.';
}

export default class Hr360Setup extends LightningElement {
    view = 'loading'; // loading | main | error
    errorMessage = '';
    saveError = '';
    tab = 'ai';

    server = {};
    ai = { provider: 'claude', apiKey: '' };
    site = { siteType: 'exp', siteId: '', siteName: '', baseUrl: '', path: '' };
    replacingKey = false;

    aiDirty = false;
    siteDirty = false;
    saving = false;
    showBanner = false;
    bannerMessage = '';

    connectedCallback() {
        this.load();
    }

    async load() {
        this.view = 'loading';
        try {
            this.applyServer(await getSetup());
        } catch (e) {
            this.errorMessage = reduceError(e);
            this.view = 'error';
        }
    }

    resetAiFromServer(state) {
        this.ai = { provider: state.provider || 'claude', apiKey: '' };
        this.replacingKey = false;
        this.aiDirty = false;
    }

    resetSiteFromServer(state) {
        this.site = {
            siteType: state.siteType || 'exp',
            siteId: state.siteId || '',
            siteName: state.siteName || '',
            baseUrl: state.baseUrl || '',
            path: state.path || ''
        };
        this.siteDirty = false;
    }

    applyServer(state) {
        this.server = state;
        this.resetAiFromServer(state);
        this.resetSiteFromServer(state);
        this.view = 'main';
    }

    // ---------- view flags ----------
    get isLoading() { return this.view === 'loading'; }
    get isMain() { return this.view === 'main'; }
    get isError() { return this.view === 'error'; }

    // ---------- derived state ----------
    get dirty() { return this.aiDirty || this.siteDirty; }
    get keySaved() { return !!this.server.keySaved && this.server.provider === this.ai.provider; }
    get showSavedKey() { return this.keySaved && !this.replacingKey; }
    get aiDone() { return this.showSavedKey || this.ai.apiKey.trim().length >= MIN_KEY_LENGTH; }
    get trimmedPath() { return (this.site.path || '').trim(); }
    get pathOk() { return this.trimmedPath.startsWith('/') && this.trimmedPath.length > 1 && !/\s/.test(this.trimmedPath); }
    get siteDone() { return !!this.site.siteId && this.pathOk; }
    get currentTabIncomplete() { return this.isAiTab ? !this.aiDone : !this.siteDone; }
    get incompleteMessage() {
        return this.isAiTab
            ? 'Complete the required AI fields to enable Save.'
            : 'Complete the required Exam Site fields to enable Save.';
    }
    get finalUrl() {
        if (!this.site.siteId || !this.site.baseUrl) return '';
        return this.site.baseUrl.replace(/\/$/, '') + (this.pathOk ? this.trimmedPath : '');
    }
    get saveDisabled() {
        if (this.saving) return true;
        return this.isAiTab ? (!this.aiDone || !this.aiDirty) : (!this.siteDone || !this.siteDirty);
    }
    get cancelDisabled() {
        if (this.saving) return true;
        return this.isAiTab ? !this.aiDirty : !this.siteDirty;
    }
    get ready() { return this.aiDone && this.siteDone && !!this.server.isConfigured && !this.dirty; }

    get overallLabel() { return this.ready ? 'Ready' : 'Setup incomplete'; }
    get overallBadgeClass() { return this.ready ? 'slds-theme_success' : 'slds-theme_warning'; }
    get lastSavedText() {
        if (!this.server.lastSavedOn) return 'Not saved yet';
        const d = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric' })
            .format(new Date(this.server.lastSavedOn));
        return 'Last saved ' + d + (this.server.lastSavedBy ? ' by ' + this.server.lastSavedBy : '');
    }

    // ---------- tab badges ----------
    get aiKind() {
        if (this.aiDone && this.server.aiConfigured && !this.aiDirty) return 'ok';
        return this.aiDone ? 'warn' : 'no';
    }
    get siteKind() {
        if (this.siteDone && this.server.siteConfigured && !this.siteDirty) return 'ok';
        return this.siteDone ? 'warn' : 'no';
    }
    static badge(kind) {
        return {
            ok: ['slds-theme_success', 'Configured'],
            warn: ['slds-theme_warning', 'Unsaved'],
            no: ['', 'Not configured']
        }[kind];
    }
    get aiBadgeClass() { return Hr360Setup.badge(this.aiKind)[0]; }
    get aiBadgeText() { return Hr360Setup.badge(this.aiKind)[1]; }
    get siteBadgeClass() { return Hr360Setup.badge(this.siteKind)[0]; }
    get siteBadgeText() { return Hr360Setup.badge(this.siteKind)[1]; }

    // ---------- tabs ----------
    get isAiTab() { return this.tab === 'ai'; }
    get isSiteTab() { return this.tab === 'site'; }
    get currentStep() { return this.tab; }
    get aiTabClass() { return 'slds-tabs_default__item' + (this.isAiTab ? ' slds-is-active' : ''); }
    get siteTabClass() { return 'slds-tabs_default__item' + (this.isSiteTab ? ' slds-is-active' : ''); }
    get aiPanelClass() { return 'slds-tabs_default__content ' + (this.isAiTab ? 'slds-show' : 'slds-hide'); }
    get sitePanelClass() { return 'slds-tabs_default__content ' + (this.isSiteTab ? 'slds-show' : 'slds-hide'); }
    goAi() {
        this.tab = 'ai';
        this.saveError = '';
        this.showBanner = false;
    }
    goSite() {
        this.tab = 'site';
        this.saveError = '';
        this.showBanner = false;
    }
    handleAiKeydown(event) {
        if (event.key === 'Enter' || event.key === ' ') {
            event.preventDefault();
            this.goAi();
        } else if (event.key === 'ArrowRight') {
            event.preventDefault();
            this.goSite();
        }
    }
    handleSiteKeydown(event) {
        if (event.key === 'Enter' || event.key === ' ') {
            event.preventDefault();
            this.goSite();
        } else if (event.key === 'ArrowLeft') {
            event.preventDefault();
            this.goAi();
        }
    }

    // ---------- child events ----------
    markDirty(kind) {
        this.showBanner = false;
        this.saveError = '';
        if (kind === 'ai') this.aiDirty = true;
        else this.siteDirty = true;
    }

    handleAiChange(event) {
        const d = event.detail;
        if (d.provider && d.provider !== this.ai.provider) {
            this.ai = { provider: d.provider, apiKey: '' };
            this.replacingKey = false;
        } else {
            const next = { ...this.ai };
            if ('apiKey' in d) next.apiKey = d.apiKey;
            this.ai = next;
            if ('replacingKey' in d) this.replacingKey = d.replacingKey;
        }
        this.markDirty('ai');
    }

    handleSiteChange(event) {
        const d = event.detail;
        if (d.siteType && d.siteType !== this.site.siteType) {
            this.site = { siteType: d.siteType, siteId: '', siteName: '', baseUrl: '', path: '' };
        } else {
            this.site = { ...this.site, ...d };
        }
        this.markDirty('site');
    }

    // ---------- actions ----------
    async handleSave() {
        if (this.saveDisabled) return;
        this.saving = true;
        this.saveError = '';
        try {
            if (this.isAiTab) {
                const state = await saveAiConfig({
                    provider: this.ai.provider,
                    apiKey: this.ai.apiKey
                });
                this.server = state;
                this.resetAiFromServer(state);
                this.bannerMessage = state.isConfigured
                    ? 'Configuration saved. Exam links and AI scoring are now active.'
                    : 'AI configuration saved. Complete Exam Site Configuration to activate exam links.';
                this.showBanner = true;
                this.dispatchEvent(new ShowToastEvent({ title: 'AI configuration saved', variant: 'success' }));
            } else {
                const state = await saveSiteConfig({
                    siteType: this.site.siteType,
                    siteId: this.site.siteId,
                    path: this.trimmedPath
                });
                this.server = state;
                this.resetSiteFromServer(state);
                this.bannerMessage = state.isConfigured
                    ? 'Configuration saved. Exam links and AI scoring are now active.'
                    : 'Exam site configuration saved. Complete AI Configuration to activate AI scoring.';
                this.showBanner = true;
                this.dispatchEvent(new ShowToastEvent({ title: 'Exam site configuration saved', variant: 'success' }));
            }
        } catch (e) {
            this.saveError = reduceError(e);
        } finally {
            this.saving = false;
        }
    }

    handleCancel() {
        this.showBanner = false;
        this.saveError = '';
        if (this.isAiTab) {
            this.resetAiFromServer(this.server);
        } else {
            this.resetSiteFromServer(this.server);
        }
    }

    handleRetry() { this.load(); }
}
