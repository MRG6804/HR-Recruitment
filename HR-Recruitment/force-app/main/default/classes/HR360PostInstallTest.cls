@IsTest
private class HR360PostInstallTest {

    @IsTest
    static void freshInstallCreatesAllThreeProviderRecordsWithAllFields() {
        Test.testInstall(new HR360PostInstall(), null);

        Map<String, AI_Config__c> allRows = AI_Config__c.getAll();
        System.assertEquals(3, allRows.size());

        AI_Config__c claude = allRows.get('claude');
        System.assertNotEquals(null, claude);
        System.assertEquals('claude', claude.Provider__c);
        System.assertEquals('claude-haiku-5-5', claude.Model__c);
        System.assertEquals(null, claude.API_Key__c);
        System.assertEquals(false, claude.Is_Configured__c);
        System.assertEquals(null, claude.Last_Saved_By__c);
        System.assertEquals(null, claude.Last_Saved_On__c);

        AI_Config__c openai = allRows.get('openai');
        System.assertNotEquals(null, openai);
        System.assertEquals('openai', openai.Provider__c);
        System.assertEquals('gpt-6-astra', openai.Model__c);
        System.assertEquals(null, openai.API_Key__c);
        System.assertEquals(false, openai.Is_Configured__c);

        AI_Config__c gemini = allRows.get('gemini');
        System.assertNotEquals(null, gemini);
        System.assertEquals('gemini', gemini.Provider__c);
        System.assertEquals('gemini-3.1-flash-lite', gemini.Model__c);
        System.assertEquals(null, gemini.API_Key__c);
        System.assertEquals(false, gemini.Is_Configured__c);
    }

    @IsTest
    static void upgradePreservesExistingValuesAndFillsBlankProviderAndModel() {
        AI_Config__c customOpenAi = new AI_Config__c(
            Name = 'openai',
            Provider__c = 'openai',
            Model__c = 'custom-gpt-model',
            API_Key__c = 'sk-proj-1234567890',
            Is_Configured__c = true,
            Last_Saved_By__c = 'Admin User',
            Last_Saved_On__c = Datetime.now()
        );
        AI_Config__c blankGemini = new AI_Config__c(
            Name = 'gemini',
            API_Key__c = 'AIza1234567890'
        );
        insert new List<AI_Config__c>{ customOpenAi, blankGemini };

        Test.testInstall(new HR360PostInstall(), new Version(1, 0));

        Map<String, AI_Config__c> allRows = AI_Config__c.getAll();
        System.assertEquals(3, allRows.size());
        System.assertEquals('custom-gpt-model', allRows.get('openai').Model__c);
        System.assertEquals('sk-proj-1234567890', allRows.get('openai').API_Key__c);
        System.assertEquals(true, allRows.get('openai').Is_Configured__c);
        System.assertEquals('Admin User', allRows.get('openai').Last_Saved_By__c);

        System.assertEquals('gemini', allRows.get('gemini').Provider__c);
        System.assertEquals('gemini-3.1-flash-lite', allRows.get('gemini').Model__c);
        System.assertEquals('AIza1234567890', allRows.get('gemini').API_Key__c);

        System.assertEquals('claude', allRows.get('claude').Provider__c);
        System.assertEquals('claude-haiku-5-5', allRows.get('claude').Model__c);
    }
}
