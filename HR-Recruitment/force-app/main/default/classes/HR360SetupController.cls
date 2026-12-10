/**
 * HR360SetupController
 * Reads and writes the three hierarchy custom settings:
 *   AI_Config__c, ExpCloud_Site_Config__c, SFSite_Config__c (org-wide defaults).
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

    @AuraEnabled
    public static SetupState getSetup() {
        SetupState state = new SetupState();

        AI_Config__c ai = AI_Config__c.getOrgDefaults();
        state.provider = ai.Provider__c;
        state.keySaved = String.isNotBlank(ai.API_Key__c);
        state.aiConfigured = ai.Is_Configured__c == true;
        Datetime latest = ai.Last_Saved_On__c;
        state.lastSavedBy = ai.Last_Saved_By__c;

        // Exactly one site type is "configured" at a time; the other is switched off on save.
        ExpCloud_Site_Config__c exp = ExpCloud_Site_Config__c.getOrgDefaults();
        SFSite_Config__c sf = SFSite_Config__c.getOrgDefaults();
        if (exp.Is_Configured__c == true) {
            state.siteType = HR360SiteService.TYPE_EXP;
            state.siteId = exp.Site_Id__c;
            state.siteName = exp.Site_Name__c;
            state.baseUrl = exp.Site_Base_URL__c;
            state.path = exp.Exam_Page_Path__c;
            state.finalUrl = exp.Final_Exam_URL__c;
            state.siteConfigured = true;
            if (exp.Last_Saved_On__c != null && (latest == null || exp.Last_Saved_On__c > latest)) {
                latest = exp.Last_Saved_On__c;
                state.lastSavedBy = exp.Last_Saved_By__c;
            }
        } else if (sf.Is_Configured__c == true) {
            state.siteType = HR360SiteService.TYPE_SF;
            state.siteId = sf.Site_Id__c;
            state.siteName = sf.Site_Name__c;
            state.baseUrl = sf.Site_Base_URL__c;
            state.path = sf.Exam_Page_Path__c;
            state.finalUrl = sf.Final_Exam_URL__c;
            state.siteConfigured = true;
            if (sf.Last_Saved_On__c != null && (latest == null || sf.Last_Saved_On__c > latest)) {
                latest = sf.Last_Saved_On__c;
                state.lastSavedBy = sf.Last_Saved_By__c;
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

        AI_Config__c ai = AI_Config__c.getOrgDefaults();
        String newKey = String.isBlank(apiKey) ? null : apiKey.trim();
        Boolean keptKey = ai.Provider__c == provider && String.isNotBlank(ai.API_Key__c);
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
        upsert ai;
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
        ExpCloud_Site_Config__c exp = ExpCloud_Site_Config__c.getOrgDefaults();
        SFSite_Config__c sf = SFSite_Config__c.getOrgDefaults();

        if (siteType == HR360SiteService.TYPE_EXP) {
            exp.Site_Id__c = site.id;
            exp.Site_Name__c = site.name;
            exp.Site_Base_URL__c = site.baseUrl;
            exp.Exam_Page_Path__c = examPath;
            exp.Final_Exam_URL__c = finalUrl;
            exp.Is_Configured__c = true;
            exp.Last_Saved_By__c = savedBy;
            exp.Last_Saved_On__c = now;
            upsert exp;
            if (sf.Id != null && sf.Is_Configured__c == true) {
                sf.Is_Configured__c = false;
                update sf;
            }
        } else {
            sf.Site_Id__c = site.id;
            sf.Site_Name__c = site.name;
            sf.Site_Base_URL__c = site.baseUrl;
            sf.Exam_Page_Path__c = examPath;
            sf.Final_Exam_URL__c = finalUrl;
            sf.Is_Configured__c = true;
            sf.Last_Saved_By__c = savedBy;
            sf.Last_Saved_On__c = now;
            upsert sf;
            if (exp.Id != null && exp.Is_Configured__c == true) {
                exp.Is_Configured__c = false;
                update exp;
            }
        }
    }
}
