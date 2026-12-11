import { LightningElement, api } from 'lwc';
import getSites from '@salesforce/apex/HR360SetupController.getSites';
import PROVIDER_ICONS from '@salesforce/resourceUrl/HR360ProviderIcons';

const TYPES = {
    exp: {
        id: 'exp', name: 'Experience Cloud site', lower: 'Experience Cloud', iconFile: 'experiencecloud.svg',
        steps: [
            ['Create or pick a site', 'In Digital Experiences, open All Sites and choose the site for candidates.'],
            ['Add the HR360 exam component to a page', 'Use Experience Builder and drag the exam component onto a new page.'],
            ['Add the page to site navigation', 'Include the exam page in the site navigation menu so it is auto-detected here.'],
            ['Publish the site', 'Changes are not visible to candidates until you publish.'],
            ['Grant guest user access', 'Give the guest profile access to the HR360 Apex classes and objects.'],
            ['Activate the site', 'Confirm the site status is Active.']
        ]
    },
    sf: {
        id: 'sf', name: 'Salesforce Site', lower: 'Salesforce', iconFile: 'salesforce.svg',
        steps: [
            ['Open Setup \u2192 Sites', 'Register a domain if your org has not done so yet.'],
            ['Create the site', 'Pick a name and set the active site home page.'],
            ['Assign the exam page', 'Enable the HR360 exam Visualforce page on the site so it is auto-detected here.'],
            ['Grant guest user access', 'Give the guest profile access to the HR360 Apex classes and objects.'],
            ['Activate the site', 'Confirm the site status is Active.']
        ]
    }
};

function reduceError(error) {
    if (error && error.body && typeof error.body.message === 'string') return error.body.message;
    return (error && error.message) || 'Unknown error.';
}

export default class Hr360SiteConfig extends LightningElement {
    @api siteId;
    @api path = '';
    @api finalUrl = '';

    _siteType = 'exp';
    @api
    get siteType() { return this._siteType; }
    set siteType(value) {
        const next = value || 'exp';
        const changed = next !== this._siteType;
        this._siteType = next;
        if (changed && this._connected) this.loadSites();
    }

    _connected = false;
    _loadToken = 0;
    _copyTimer = null;
    sites = [];
    loading = false;
    loadError = '';
    activeGuideSections = [];
    copied = false;

    connectedCallback() {
        this._connected = true;
        this.loadSites();
    }

    disconnectedCallback() {
        this._connected = false;
        if (this._copyTimer) {
            clearTimeout(this._copyTimer);
            this._copyTimer = null;
        }
    }

    async loadSites() {
        const token = ++this._loadToken;
        this.loading = true;
        this.loadError = '';
        try {
            const result = await getSites({ siteType: this._siteType });
            if (token === this._loadToken) {
                this.sites = result || [];
                const selected = this.sites.find((s) => s.id === this.siteId);
                if (selected && !this.trimmedPath && selected.defaultPath) {
                    this.fire({ path: selected.defaultPath });
                }
            }
        } catch (e) {
            if (token === this._loadToken) {
                this.sites = [];
                this.loadError = reduceError(e);
            }
        } finally {
            if (token === this._loadToken) this.loading = false;
        }
    }

    // ---------- site type ----------
    get typeTiles() {
        return Object.values(TYPES).map((t) => ({
            ...t,
            iconUrl: PROVIDER_ICONS + '/' + t.iconFile,
            inputId: 'sitetype-' + t.id,
            isSelected: t.id === this._siteType
        }));
    }
    get typeLower() { return TYPES[this._siteType].lower; }

    // ---------- sites ----------
    get siteOptions() {
        return this.sites.map((s) => ({
            label: s.baseUrl ? s.name + ' (' + s.baseUrl + ')' : s.name,
            value: s.id
        }));
    }
    get hasSites() { return !this.loading && this.sites.length > 0; }
    get noSites() { return !this.loading && this.sites.length === 0; }

    // ---------- guide ----------
    get steps() { return TYPES[this._siteType].steps.map((s, i) => ({ n: i + 1, title: s[0], body: s[1] })); }
    get guideSectionLabel() {
        return 'Set up your ' + this.typeLower + ' site (' + TYPES[this._siteType].steps.length + ' steps)';
    }
    handleGuideToggle(event) {
        this.activeGuideSections = event.detail.openSections;
    }

    // ---------- path / url ----------
    get trimmedPath() { return (this.path || '').trim(); }
    get urlText() { return this.finalUrl || 'Select a site to preview the link'; }
    get noUrl() { return !this.finalUrl; }
    get copyText() { return this.copied ? 'Copied' : 'Copy link'; }

    fire(detail) { this.dispatchEvent(new CustomEvent('sitechange', { detail })); }

    handleType(event) {
        const id = event.target.value;
        if (id !== this._siteType) this.fire({ siteType: id });
    }
    handleSite(event) {
        const site = this.sites.find((s) => s.id === event.detail.value);
        if (!site) return;
        this.fire({
            siteId: site.id,
            siteName: site.name,
            baseUrl: site.baseUrl,
            path: site.defaultPath || ''
        });
    }
    handlePath(event) {
        this.fire({ path: event.detail.value });
    }
    openGuide() { this.activeGuideSections = ['guide']; }
    handleRefresh() { this.loadSites(); }

    async handleCopy() {
        if (!this.finalUrl) return;
        try {
            await navigator.clipboard.writeText(this.finalUrl);
            this.copied = true;
            if (this._copyTimer) clearTimeout(this._copyTimer);
            // eslint-disable-next-line @lwc/lwc/no-async-operation
            this._copyTimer = setTimeout(() => {
                this.copied = false;
                this._copyTimer = null;
            }, 1500);
        } catch {
            // Clipboard blocked: the URL is still selectable in the preview box.
        }
    }
    handleOpen() {
        if (this.finalUrl) window.open(this.finalUrl, '_blank', 'noopener');
    }
}
