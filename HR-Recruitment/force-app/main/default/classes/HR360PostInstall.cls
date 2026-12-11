/**
 * HR360PostInstall
 * Post-install script (InstallHandler) that creates the three AI provider records
 * (claude, openai, gemini) in AI_Config__c with all custom setting fields initialized
 * and their default Model__c values populated, without overwriting existing configuration.
 */
global without sharing class HR360PostInstall implements InstallHandler {

    @TestVisible
    private static final List<String> PROVIDER_ORDER = new List<String>{
        'claude',
        'openai',
        'gemini'
    };

    @TestVisible
    private static final Map<String, String> DEFAULT_MODELS = new Map<String, String>{
        'claude' => 'claude-haiku-5-5',
        'openai' => 'gpt-6-astra',
        'gemini' => 'gemini-3.1-flash-lite'
    };

    global void onInstall(InstallContext context) {
        initializeAiConfigDefaults();
    }

    @TestVisible
    private static void initializeAiConfigDefaults() {
        Map<String, AI_Config__c> existing = AI_Config__c.getAll();
        List<AI_Config__c> toUpsert = new List<AI_Config__c>();

        for (String provider : PROVIDER_ORDER) {
            if (!existing.containsKey(provider)) {
                toUpsert.add(new AI_Config__c(
                    Name = provider,
                    Provider__c = provider,
                    Model__c = DEFAULT_MODELS.get(provider),
                    API_Key__c = null,
                    Is_Configured__c = false,
                    Last_Saved_By__c = null,
                    Last_Saved_On__c = null
                ));
                continue;
            }

            AI_Config__c row = existing.get(provider);
            Boolean changed = false;
            if (String.isBlank(row.Provider__c)) {
                row.Provider__c = provider;
                changed = true;
            }
            if (String.isBlank(row.Model__c)) {
                row.Model__c = DEFAULT_MODELS.get(provider);
                changed = true;
            }
            if (changed) {
                toUpsert.add(row);
            }
        }

        if (!toUpsert.isEmpty()) {
            upsert toUpsert;
        }
    }
}
