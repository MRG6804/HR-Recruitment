import { LightningElement, api } from 'lwc';
import PROVIDER_ICONS from '@salesforce/resourceUrl/HR360ProviderIcons';

const PROVIDERS = [
    {
        id: 'claude', name: 'Claude', vendor: 'Anthropic', consoleName: 'Anthropic Console',
        iconFile: 'claude.svg',
        placeholder: 'sk-ant-api03-\u2026',
        steps: [
            ['Sign in to the Anthropic Console', 'Use the account that owns your organisation\u2019s billing.'],
            ['Go to Settings \u2192 API Keys', 'Keys are shared per workspace, so confirm the correct workspace is selected.'],
            ['Choose Create Key and name it \u201cHR360\u201d', 'Naming it after the package keeps the key easy to audit later.'],
            ['Copy the key \u2014 it is shown only once', 'If you lose it, revoke it and create a new one. Never email the key to a colleague.'],
            ['Confirm billing and credits are enabled', 'Requests fail when the workspace has no credit balance.']
        ]
    },
    {
        id: 'openai', name: 'ChatGPT', vendor: 'OpenAI', consoleName: 'OpenAI Platform',
        iconFile: 'openai.svg',
        placeholder: 'sk-proj-\u2026',
        steps: [
            ['Sign in to the OpenAI Platform', 'Use the account that owns your organisation\u2019s billing.'],
            ['Open API keys', 'Find it in the left navigation of the dashboard.'],
            ['Create new secret key', 'Name it \u201cHR360\u201d so it is easy to audit later.'],
            ['Copy the key \u2014 it is shown only once', 'If you lose it, revoke it and create a new one.'],
            ['Confirm billing is enabled for the project', 'Requests are rejected when the project has no billing set up.']
        ]
    },
    {
        id: 'gemini', name: 'Gemini', vendor: 'Google', consoleName: 'Google AI Studio',
        iconFile: 'gemini.svg',
        placeholder: 'AIza\u2026',
        steps: [
            ['Open Google AI Studio', 'Sign in with the Google account your organisation uses.'],
            ['Choose Get API key', 'It is in the left navigation.'],
            ['Create the key in a Google Cloud project', 'Pick an existing project or create one called \u201cHR360\u201d.'],
            ['Copy the key', 'Store it only in the field below, never in email or chat.']
        ]
    }
];

export default class Hr360AiConfig extends LightningElement {
    @api provider;
    @api apiKey = '';
    @api keySaved = false;
    @api replacingKey = false;
    @api savedBy;
    @api savedOn;

    activeGuideSections = ['guide'];
    showKey = false;

    // ---------- provider ----------
    get current() { return PROVIDERS.find((p) => p.id === this.provider) || PROVIDERS[0]; }
    get tiles() {
        return PROVIDERS.map((p) => ({
            ...p,
            iconUrl: PROVIDER_ICONS + '/' + p.iconFile,
            inputId: 'provider-' + p.id,
            isSelected: p.id === this.provider
        }));
    }
    get providerName() { return this.current.name; }
    get vendor() { return this.current.vendor; }
    get apiKeyLabel() { return this.vendor + ' API key'; }
    get consoleName() { return this.current.consoleName; }
    get isClaude() { return this.current.id === 'claude'; }
    get isOpenai() { return this.current.id === 'openai'; }
    get keyPlaceholder() { return this.current.placeholder; }

    // ---------- guide ----------
    get steps() {
        const list = this.current.steps;
        return list.map((s, i) => ({ n: i + 1, title: s[0], body: s[1], hasLink: i === 0, isLast: i === list.length - 1 }));
    }
    get guideSectionLabel() {
        return 'How to get your ' + this.providerName + ' API key (' + this.current.steps.length + ' steps \u00b7 ' + this.consoleName + ')';
    }
    handleGuideToggle(event) {
        this.activeGuideSections = event.detail.openSections;
    }

    // ---------- key ----------
    get showSavedKey() { return this.keySaved && !this.replacingKey; }
    get showKeyInput() { return !this.showSavedKey; }
    get keyType() { return this.showKey ? 'text' : 'password'; }
    get showKeyText() { return this.showKey ? 'Hide key' : 'Show key'; }
    get showKeyIcon() { return this.showKey ? 'utility:hide' : 'utility:preview'; }
    get savedText() {
        const parts = [];
        if (this.savedOn) {
            const d = new Intl.DateTimeFormat('en-GB', { day: 'numeric', month: 'short', year: 'numeric' }).format(new Date(this.savedOn));
            parts.push('last updated ' + d);
        }
        if (this.savedBy) {
            parts.push('by ' + this.savedBy);
        }
        return parts.join(' ');
    }

    fire(detail) { this.dispatchEvent(new CustomEvent('aichange', { detail })); }

    handleProvider(event) {
        this.activeGuideSections = ['guide'];
        this.fire({ provider: event.target.value });
    }
    handleKey(event) {
        this.fire({ apiKey: event.detail.value });
    }
    handleReplace() { this.fire({ replacingKey: true, apiKey: '' }); }
    toggleShowKey() { this.showKey = !this.showKey; }
}
