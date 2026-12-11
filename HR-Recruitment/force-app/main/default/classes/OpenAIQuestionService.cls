public with sharing class OpenAIQuestionService
{
    private static final String ENDPOINT = LLM_Base_URL__mdt.getInstance('OpenAI').Base_URL__c;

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
            WHERE Provider__c = 'openai'
            LIMIT 1
        ];
        if (cfg.isEmpty() || cfg[0] == null || String.isBlank(cfg[0].API_Key__c))
        {
            throw new AuraHandledException('OpenAI API key is not configured. Please contact your administrator.');
        }
        String model = cfg[0].Model__c;

        String safeResume = LLMQuestionUtil.truncateResume(resumeText);

        // temperature is intentionally not sent: newer OpenAI models reject non-default values
        Map<String, Object> body = new Map<String, Object>();
        body.put('model', model);
        body.put('messages', new List<Object>{
            new Map<String, Object>{ 'role' => 'system', 'content' => LLMQuestionUtil.buildSystemPrompt(numQuestions, LLMQuestionUtil.STRICT_NOTE) },
            new Map<String, Object>{ 'role' => 'user', 'content' => LLMQuestionUtil.buildUserPrompt(safeResume, jobDescriptionText, numQuestions) }
        });
        body.put('response_format', new Map<String, Object>{
            'type' => 'json_schema',
            'json_schema' => new Map<String, Object>{
                'name' => 'interview_questions',
                'strict' => true,
                'schema' => LLMQuestionUtil.buildStrictSchema()
            }
        });

        HttpRequest req = new HttpRequest();
        req.setEndpoint(ENDPOINT);
        req.setMethod('POST');
        req.setHeader('Content-Type', 'application/json');
        req.setHeader('Authorization', 'Bearer ' + cfg[0].API_Key__c);
        req.setBody(JSON.serialize(body));
        req.setTimeout(120000);

        HttpResponse res;
        try
        {
            res = new Http().send(req);
        }
        catch (Exception e)
        {
            throw new AuraHandledException('Could not reach OpenAI: ' + e.getMessage());
        }

        System.debug('OpenAI status: ' + res.getStatusCode());
        if (res.getStatusCode() != 200)
        {
            throw new AuraHandledException(LLMQuestionUtil.friendlyError('OpenAI', res));
        }

        return LLMQuestionUtil.parseQuestions(extractText(res.getBody()), numQuestions);
    }

    private static String extractText(String responseBody)
    {
        Map<String, Object> resp = (Map<String, Object>) JSON.deserializeUntyped(responseBody);
        List<Object> choices = (List<Object>) resp.get('choices');
        if (choices == null || choices.isEmpty())
        {
            throw new AuraHandledException('OpenAI returned no result. Please try again.');
        }

        Map<String, Object> choice = (Map<String, Object>) choices[0];
        Map<String, Object> message = (Map<String, Object>) choice.get('message');

        if (message != null && message.get('refusal') != null)
        {
            throw new AuraHandledException('OpenAI declined to process this request: ' + String.valueOf(message.get('refusal')));
        }
        if ((String) choice.get('finish_reason') == 'length')
        {
            throw new AuraHandledException('OpenAI response was cut off. Please try again.');
        }

        String content = (message != null) ? (String) message.get('content') : null;
        if (String.isBlank(content))
        {
            throw new AuraHandledException('OpenAI returned an empty response. Please try again.');
        }
        return content;
    }
}