@IsTest
private class HR360SetupControllerTest {

    @TestSetup
    static void seedPostInstallRecords() {
        Test.testInstall(new HR360PostInstall(), null);
    }

    private static HR360SiteService.SiteOption site(String siteId, String name, String baseUrl, String defaultPath) {
        HR360SiteService.SiteOption s = new HR360SiteService.SiteOption();
        s.id = siteId;
        s.name = name;
        s.baseUrl = baseUrl;
        s.defaultPath = defaultPath;
        return s;
    }

    private static String request(String provider, String key, String type) {
        return JSON.serialize(new Map<String, String>{
            'provider' => provider,
            'apiKey' => key,
            'siteType' => type,
            'siteId' => '0DM000000000001',
            'path' => '/exampage'
        });
    }

    @IsTest
    static void saveEachTabIndependentlyAndVerifyAllCustomSettingFields() {
        HR360SiteService.testSites = new List<HR360SiteService.SiteOption>{
            site('0DB000000000001', 'HR360 Portal', 'https://example.my.site.com/HR360Portal/s', '/exampage')
        };

        HR360SetupController.SetupState aiOnly =
            HR360SetupController.saveAiConfig('claude', 'sk-ant-1234567890');
        System.assertEquals(true, aiOnly.aiConfigured);
        System.assertEquals(false, aiOnly.siteConfigured);
        System.assertEquals(false, aiOnly.isConfigured);
        System.assertEquals(true, aiOnly.keySaved);
        System.assertEquals('claude', aiOnly.provider);

        AI_Config__c ai = AI_Config__c.getInstance('claude');
        System.assertNotEquals(null, ai);
        System.assertEquals('claude', ai.Provider__c);
        System.assertEquals('claude-haiku-5-5', ai.Model__c);
        System.assertEquals('sk-ant-1234567890', ai.API_Key__c);
        System.assertEquals(true, ai.Is_Configured__c);
        System.assertEquals(UserInfo.getName(), ai.Last_Saved_By__c);
        System.assertNotEquals(null, ai.Last_Saved_On__c);

        HR360SetupController.SetupState both =
            HR360SetupController.saveSiteConfig('exp', '0DB000000000001', '/exampage');
        System.assertEquals(true, both.aiConfigured);
        System.assertEquals(true, both.siteConfigured);
        System.assertEquals(true, both.isConfigured);
        System.assertEquals('https://example.my.site.com/HR360Portal/s/exampage', both.finalUrl);

        Exam_Site_Config__c siteCfg = Exam_Site_Config__c.getOrgDefaults();
        System.assertEquals('exp', siteCfg.Site_Type__c);
        System.assertEquals('0DB000000000001', siteCfg.Site_Id__c);
        System.assertEquals('HR360 Portal', siteCfg.Site_Name__c);
        System.assertEquals('https://example.my.site.com/HR360Portal/s', siteCfg.Site_Base_URL__c);
        System.assertEquals('/exampage', siteCfg.Exam_Page_Path__c);
        System.assertEquals('https://example.my.site.com/HR360Portal/s/exampage', siteCfg.Final_Exam_URL__c);
        System.assertEquals(true, siteCfg.Is_Configured__c);
        System.assertEquals(UserInfo.getName(), siteCfg.Last_Saved_By__c);
        System.assertNotEquals(null, siteCfg.Last_Saved_On__c);
    }

    @IsTest
    static void saveAndReloadExperienceCloud() {
        HR360SiteService.testSites = new List<HR360SiteService.SiteOption>{
            site('0DM000000000001', 'HR360 Candidate Portal', 'https://example.my.site.com/hr360-candidates', '/exampage')
        };

        HR360SetupController.SetupState saved =
            HR360SetupController.saveConfig(request('claude', 'sk-ant-1234567890', 'exp'));

        System.assertEquals(true, saved.isConfigured);
        System.assertEquals(true, saved.keySaved);
        System.assertEquals('exp', saved.siteType);
        System.assertEquals('/exampage', saved.path);
        System.assertEquals('https://example.my.site.com/hr360-candidates/exampage',
            Exam_Site_Config__c.getOrgDefaults().Final_Exam_URL__c);
    }

    @IsTest
    static void switchingSiteTypeUpdatesTheSingleConfigRecord() {
        HR360SiteService.testSites = new List<HR360SiteService.SiteOption>{
            site('0DM000000000001', 'HR360 Exam', 'https://example.my.salesforce-sites.com', '/ExamPage')
        };

        HR360SetupController.saveConfig(request('openai', 'sk-proj-1234567890', 'exp'));
        Id recordId = Exam_Site_Config__c.getOrgDefaults().Id;

        HR360SetupController.SetupState s =
            HR360SetupController.saveConfig(request('openai', null, 'sf'));

        System.assertEquals('sf', s.siteType);
        System.assertEquals(true, s.isConfigured);

        Exam_Site_Config__c siteCfg = Exam_Site_Config__c.getOrgDefaults();
        System.assertEquals(recordId, siteCfg.Id);
        System.assertEquals('sf', siteCfg.Site_Type__c);
        System.assertEquals('0DM000000000001', siteCfg.Site_Id__c);
        System.assertEquals('HR360 Exam', siteCfg.Site_Name__c);
        System.assertEquals('https://example.my.salesforce-sites.com', siteCfg.Site_Base_URL__c);
        System.assertEquals('/exampage', siteCfg.Exam_Page_Path__c);
        System.assertEquals('https://example.my.salesforce-sites.com/exampage', siteCfg.Final_Exam_URL__c);
        System.assertEquals(true, siteCfg.Is_Configured__c);
        System.assertEquals(UserInfo.getName(), siteCfg.Last_Saved_By__c);
        System.assertNotEquals(null, siteCfg.Last_Saved_On__c);

        HR360SetupController.SetupState backToExp =
            HR360SetupController.saveSiteConfig('exp', '0DM000000000001', '/exampage');
        System.assertEquals('exp', backToExp.siteType);
        System.assertEquals('exp', Exam_Site_Config__c.getOrgDefaults().Site_Type__c);
        System.assertEquals(true, Exam_Site_Config__c.getOrgDefaults().Is_Configured__c);
    }

    @IsTest
    static void saveRejectsBadInput() {
        HR360SiteService.testSites = new List<HR360SiteService.SiteOption>{
            site('0DM000000000001', 'HR360 Candidate Portal', 'https://example.my.site.com/hr360-candidates', '/exampage')
        };
        List<String> bad = new List<String>{
            '',
            '{not-json',
            request('unknown', 'sk-1234567890', 'exp'),
            request('claude', 'short', 'exp'),
            request('claude', null, 'exp'),
            request('claude', 'sk-ant-1234567890', 'other'),
            JSON.serialize(new Map<String, String>{
                'provider' => 'claude', 'apiKey' => 'sk-ant-1234567890',
                'siteType' => 'exp', 'siteId' => '0DM000000000001', 'path' => 'nope' }),
            JSON.serialize(new Map<String, String>{
                'provider' => 'claude', 'apiKey' => 'sk-ant-1234567890',
                'siteType' => 'exp', 'siteId' => '0DM000000000001', 'path' => '/bad path' }),
            JSON.serialize(new Map<String, String>{
                'provider' => 'claude', 'apiKey' => 'sk-ant-1234567890',
                'siteType' => 'exp', 'siteId' => '0DM999999999999', 'path' => '/exampage' })
        };
        for (String body : bad) {
            try {
                HR360SetupController.saveConfig(body);
                System.assert(false, 'Expected a validation error');
            } catch (AuraHandledException e) {
                System.assertNotEquals(null, e.getMessage());
            }
        }
        try {
            HR360SetupController.getSites('unknown');
            System.assert(false, 'Expected unknown site type error');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
    }

    @IsTest
    static void siteListsAndHelpersWork() {
        List<HR360SiteService.SiteOption> expSites = HR360SetupController.getSites('exp');
        List<HR360SiteService.SiteOption> sfSites = HR360SetupController.getSites('sf');
        System.assertNotEquals(null, expSites);
        System.assertNotEquals(null, sfSites);

        System.assertEquals(null, HR360SiteService.buildUrl(null, '/x'));
        System.assertEquals('https://example.my.site.com/hr360/s',
            HR360SiteService.fromLoginUrl('https://example.my.site.com/hr360/s/login?ec=302'));
        System.assertEquals(null, HR360SiteService.fromLoginUrl(null));
    }

    @IsTest
    static void switchingProviderSwitchesConfiguredRowAndKeepsPostInstallModel() {
        HR360SetupController.saveAiConfig('claude', 'sk-ant-1234567890');
        HR360SetupController.saveAiConfig('openai', 'sk-proj-1234567890');

        AI_Config__c claude = AI_Config__c.getInstance('claude');
        AI_Config__c openai = AI_Config__c.getInstance('openai');
        System.assertEquals(false, claude.Is_Configured__c);
        System.assertEquals('claude', claude.Provider__c);
        System.assertEquals('claude-haiku-5-5', claude.Model__c);
        System.assertEquals(true, openai.Is_Configured__c);
        System.assertEquals('openai', openai.Provider__c);
        System.assertEquals('gpt-6-astra', openai.Model__c);

        // Existing row with blank Provider__c still gets Provider__c set on update without touching Model__c
        openai.Provider__c = null;
        openai.Model__c = null;
        update openai;
        HR360SetupController.saveAiConfig('openai', null);
        AI_Config__c reloaded = AI_Config__c.getInstance('openai');
        System.assertEquals('openai', reloaded.Provider__c);
        System.assertEquals(null, reloaded.Model__c);

        delete reloaded;
        try {
            HR360SetupController.saveAiConfig('openai', 'sk-proj-1234567890');
            System.assert(false, 'Expected missing record error');
        } catch (AuraHandledException e) {
            System.assertNotEquals(null, e.getMessage());
        }
    }
}
