public with sharing class LLMQuestionService
{
    public static List<String> generateQuestions(String resumeText, Integer numQuestions, String jobDescriptionText)
    {
        List<AI_Config__c> cfg = [
            SELECT Id, Name, Provider__c, API_Key__c
            FROM AI_Config__c
            WHERE API_Key__c != null
            LIMIT 1
        ];
        String llm = cfg[0].Provider__c;

        if (llm == 'gemini')
        {
            return GeminiQuestionService.generateQuestions(resumeText, numQuestions, jobDescriptionText);
        }
        else if (llm == 'openai')
        {
            return OpenAIQuestionService.generateQuestions(resumeText, numQuestions, jobDescriptionText);
        }
        else if (llm == 'claude')
        {
            return ClaudeQuestionService.generateQuestions(resumeText, numQuestions, jobDescriptionText);
        }

        throw new AuraHandledException('Unsupported LLM Name "' + cfg[0].Provider__c + '". Use Gemini, ChatGPT or Claude in LLM Configuration.');
    }
}