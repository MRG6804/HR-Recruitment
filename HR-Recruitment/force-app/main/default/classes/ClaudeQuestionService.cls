public with sharing class ClaudeQuestionService
{
    private static final String ENDPOINT = LLM_Base_URL__mdt.getInstance('Claude').Base_URL__c;
    // private static final String API_VERSION = '2023-06-01';
    private static final Integer MAX_TOKENS = 4096;

    public static List<String> generateQuestions(String resumeText, Integer numQuestions, String jobDescriptionText)
    {
        if (String.isBlank(resumeText))
        {
            throw new AuraHandledException('Resume text is required');
        }
        if (numQuestions == null || numQuestions <= 0)
        {
            numQuestions = 10;
        }

        List<AI_Config__c> cfg = [
            SELECT Id, Name, Provider__c, Model__c, API_Key__c
            FROM AI_Config__c
            WHERE Provider__c = 'claude'
            LIMIT 1
        ];
        if (cfg.isEmpty() || cfg[0] == null || String.isBlank(cfg[0].API_Key__c))
        {
            throw new AuraHandledException('Claude API key is not configured. Please contact your administrator.');
        }
        String model = cfg[0].Model__c;

        String safeResume = LLMQuestionUtil.truncateResume(resumeText);

        Map<String, Object> body = new Map<String, Object>();
        body.put('model', model);
        body.put('max_tokens', MAX_TOKENS);
        body.put('system', LLMQuestionUtil.buildSystemPrompt(numQuestions, LLMQuestionUtil.STRICT_NOTE));
        body.put('messages', new List<Object>{
            new Map<String, Object>{ 'role' => 'user', 'content' => LLMQuestionUtil.buildUserPrompt(safeResume, jobDescriptionText, numQuestions) }
        });
        body.put('thinking', new Map<String, Object>{ 'type' => 'disabled' }); // plain extraction task, keep it fast and cheap
        body.put('output_config', new Map<String, Object>{
            'format' => new Map<String, Object>{
                'type' => 'json_schema',
                'schema' => LLMQuestionUtil.buildStrictSchema()
            }
        });

        HttpRequest req = new HttpRequest();
        req.setEndpoint(ENDPOINT);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('x-api-key', cfg[0].API_Key__c);
        // req.setHeader('anthropic-version', API_VERSION);
        req.setBody(JSON.serialize(body));
        req.setTimeout(120000);
        system.debug('Claude body : ' + body);

        HttpResponse res;
        try
        {
            res = new Http().send(req);
        }
        catch (Exception e)
        {
            throw new AuraHandledException('Could not reach Claude: ' + e.getMessage());
        }

        System.debug('Claude status: ' + res.getStatusCode());
        if (res.getStatusCode() != 200)
        {
            throw new AuraHandledException(LLMQuestionUtil.friendlyError('Claude', res));
        }

        return LLMQuestionUtil.parseQuestions(extractText(res.getBody()), numQuestions);
    }

    private static String extractText(String responseBody)
    {
        Map<String, Object> resp = (Map<String, Object>) JSON.deserializeUntyped(responseBody);

        String stopReason = (String) resp.get('stop_reason');
        if (stopReason == 'refusal')
        {
            throw new AuraHandledException('Claude declined to process this request.');
        }
        if (stopReason == 'max_tokens')
        {
            throw new AuraHandledException('Claude response was cut off. Please try again.');
        }

        List<Object> blocks = (List<Object>) resp.get('content');
        String text = '';
        if (blocks != null)
        {
            for (Object b : blocks)
            {
                Map<String, Object> block = (Map<String, Object>) b;
                if ((String) block.get('type') == 'text' && block.get('text') != null)
                {
                    text += (String) block.get('text');
                }
            }
        }
        if (String.isBlank(text))
        {
            throw new AuraHandledException('Claude returned an empty response. Please try again.');
        }
        return text;
    }
}