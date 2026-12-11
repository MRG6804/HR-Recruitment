/**
 * HR360SetupController
 * Reads and writes the two custom settings:
 *   AI_Config__c (List), Exam_Site_Config__c (Hierarchy org-wide defaults).
 */
public with sharing class HR360SetupController {

    private static final Set<String> VALID_PROVIDERS = new Set<String>{ 'claude', 'openai', 'gemini' };

    public class SetupState {
        @AuraEnabled public Boolean isConfigured = false;
        @AuraEnabled public Boolean aiConfigured = false;
        @AuraEnabled public Boolean siteConfigured = false;
        @AuraEnabled public String provider;
        @AuraEnabled public Boolean keySaved = false; // the key itself is never sent to the browser
        @AuraEnabled public String siteType = HR360SiteService.TYPE_EXP;
        @AuraEnabled public String siteId;
        @AuraEnabled public String siteName;
        @AuraEnabled public String baseUrl;
        @AuraEnabled public String path;
        @AuraEnabled public String finalUrl;
        @AuraEnabled public String lastSavedBy;
        @AuraEnabled public Datetime lastSavedOn;
    }

    public class SaveRequest {
        public String provider;
        public String apiKey;
        public String siteType;
        public String siteId;
        public String path;
    }

    private static void fail(String message) {
        AuraHandledException e = new AuraHandledException(message);
        e.setMessage(message);
        throw e;
    }

    private static AI_Config__c getConfiguredAi() {
        for (AI_Config__c row : AI_Config__c.getAll().values()) {
            if (row.Is_Configured__c == true) {
                return row;
            }
        }
        return null;
    }

    @AuraEnabled
    public static SetupState getSetup() {
        SetupState state = new SetupState();

        AI_Config__c ai = getConfiguredAi();
        Datetime latest = null;
        if (ai != null) {
            state.provider = String.isNotBlank(ai.Provider__c) ? ai.Provider__c : ai.Name;
            state.keySaved = String.isNotBlank(ai.API_Key__c);
            state.aiConfigured = true;
            latest = ai.Last_Saved_On__c;
            state.lastSavedBy = ai.Last_Saved_By__c;
        }

        Exam_Site_Config__c siteCfg = Exam_Site_Config__c.getOrgDefaults();
        if (siteCfg.Is_Configured__c == true) {
            state.siteType = HR360SiteService.isValidType(siteCfg.Site_Type__c)
                ? siteCfg.Site_Type__c
                : HR360SiteService.TYPE_EXP;
            state.siteId = siteCfg.Site_Id__c;
            state.siteName = siteCfg.Site_Name__c;
            state.baseUrl = siteCfg.Site_Base_URL__c;
            state.path = siteCfg.Exam_Page_Path__c;
            state.finalUrl = siteCfg.Final_Exam_URL__c;
            state.siteConfigured = true;
            if (siteCfg.Last_Saved_On__c != null && (latest == null || siteCfg.Last_Saved_On__c > latest)) {
                latest = siteCfg.Last_Saved_On__c;
                state.lastSavedBy = siteCfg.Last_Saved_By__c;
            }
        }
        state.lastSavedOn = latest;
        state.isConfigured = state.aiConfigured && state.siteConfigured;
        return state;
    }

    @AuraEnabled
    public static List<HR360SiteService.SiteOption> getSites(String siteType) {
        if (!HR360SiteService.isValidType(siteType)) {
            fail('Unknown site type.');
        }
        return HR360SiteService.getActiveSites(siteType);
    }

    @AuraEnabled
    public static SetupState saveAiConfig(String provider, String apiKey) {
        saveAi(provider, apiKey, System.now(), UserInfo.getName());
        return getSetup();
    }

    @AuraEnabled
    public static SetupState saveSiteConfig(String siteType, String siteId, String path) {
        saveSite(siteType, siteId, path, System.now(), UserInfo.getName());
        return getSetup();
    }

    @AuraEnabled
    public static SetupState saveConfig(String requestJson) {
        if (String.isBlank(requestJson)) {
            fail('Invalid configuration request.');
        }
        SaveRequest req;
        try {
            req = (SaveRequest) JSON.deserialize(requestJson, SaveRequest.class);
        } catch (JSONException e) {
            fail('Invalid configuration request.');
        }
        if (req == null) {
            fail('Invalid configuration request.');
        }

        Datetime now = System.now();
        String savedBy = UserInfo.getName();
        saveAi(req.provider, req.apiKey, now, savedBy);
        saveSite(req.siteType, req.siteId, req.path, now, savedBy);
        return getSetup();
    }

    private static void saveAi(String provider, String apiKey, Datetime now, String savedBy) {
        if (String.isBlank(provider) || !VALID_PROVIDERS.contains(provider)) {
            fail('Choose a provider.');
        }

        Map<String, AI_Config__c> allAi = AI_Config__c.getAll();
        AI_Config__c ai = allAi.get(provider);
        if (ai == null) {
            fail('AI configuration record not found for "' + provider + '". Run HR360PostInstall first.');
        }

        String newKey = String.isBlank(apiKey) ? null : apiKey.trim();
        Boolean keptKey = String.isNotBlank(ai.API_Key__c);
        if (newKey == null && !keptKey) {
            fail('Enter the API key for the selected provider.');
        }
        if (newKey != null && newKey.length() < 10) {
            fail('Enter a valid key. Keys are at least 10 characters.');
        }

        ai.Provider__c = provider;
        if (newKey != null) {
            ai.API_Key__c = newKey;
        }
        ai.Is_Configured__c = true;
        ai.Last_Saved_By__c = savedBy;
        ai.Last_Saved_On__c = now;

        List<AI_Config__c> toUpdate = new List<AI_Config__c>{ ai };
        for (AI_Config__c other : allAi.values()) {
            if (other.Name != provider && other.Is_Configured__c == true) {
                other.Is_Configured__c = false;
                toUpdate.add(other);
            }
        }
        update toUpdate;
    }

    private static void saveSite(String siteType, String siteId, String path, Datetime now, String savedBy) {
        String examPath = path != null ? path.trim() : null;
        if (!HR360SiteService.isValidType(siteType)) {
            fail('Choose a site type.');
        }
        if (!HR360SiteService.isValidPath(examPath)) {
            fail('Enter an exam page path that starts with "/".');
        }
        HR360SiteService.SiteOption site = HR360SiteService.findSite(siteType, siteId);
        if (site == null || String.isBlank(site.baseUrl)) {
            fail('The selected site is not active or could not be found. Pick an active site.');
        }

        String finalUrl = HR360SiteService.buildUrl(site.baseUrl, examPath);
        Exam_Site_Config__c siteCfg = Exam_Site_Config__c.getOrgDefaults();
        siteCfg.Site_Type__c = siteType;
        siteCfg.Site_Id__c = site.id;
        siteCfg.Site_Name__c = site.name;
        siteCfg.Site_Base_URL__c = site.baseUrl;
        siteCfg.Exam_Page_Path__c = examPath;
        siteCfg.Final_Exam_URL__c = finalUrl;
        siteCfg.Is_Configured__c = true;
        siteCfg.Last_Saved_By__c = savedBy;
        siteCfg.Last_Saved_On__c = now;
        upsert siteCfg;
    }
}
