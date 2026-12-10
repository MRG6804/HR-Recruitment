public without sharing class ProcessResumeController
{
    // Max resume size we hand to the browser as base64 (Apex sync heap is 6 MB: blob + base64 copy must fit)
    private static final Integer MAX_FILE_BYTES = 2 * 1024 * 1024;
    private static final Integer MAX_RESUME_TEXT = 131000; // Techwize_HR360__Resume_Text__c Long Text Area limit is 131072

    @AuraEnabled(cacheable=true)
    public static List<Technology__C> getTechnologyNames() 
    {
        List<Technology__C> techList = [SELECT Id, Name FROM Technology__C];
        return techList;
    }
    
    @AuraEnabled(cacheable=true)
    public static List<Job_Description__c> getJobDescriptions() 
    {
        List<Job_Description__c> jdList = [SELECT Id, Name, Technology__c FROM Job_Description__c];
        System.debug(':: jdList :: ' + jdList);
        return jdList;
    }
    
    @AuraEnabled
    public static string getVerificationCode(String email)
    {
        try 
        {
            List<Candidate__c> lstCandidate = [SELECT Verification_Code__c, Test_Status__c FROM Candidate__c WHERE Candidate_Email__c = :email];
            
            if (lstCandidate.isEmpty()) 
            {
                return 'No candidate found with this email. Please contact recruiter.';
            }
            Candidate__c candidate = lstCandidate[0];
            if(candidate.Test_Status__c != 'Not Started') 
            {
                return 'You have already attempted this exam before.';
            } 
            else 
            {
                if(candidate != null) 
                {
                    if(candidate.Verification_Code__c != null) 
                    {
                        return candidate.Verification_Code__c;
                    } 
                    else 
                    {
                        return 'Verification code not exist, contact HR.';
                    }
                } 
                else 
                {
                    return 'Please enter valid email address.';
                }
            }
        } 
        catch (Exception e) 
        {
            throw new AuraHandledException(e.getMessage());
        }
    }
    
    public static String sendVerificationCode(String canEmail, String recEmail) 
    {
        try 
        {
            List<Candidate__c> candidates = [SELECT Id, Candidate_Email__c FROM Candidate__c WHERE Candidate_Email__c = :canEmail LIMIT 1];
            
            if (candidates.isEmpty()) 
            {
                return 'No candidate found with this email. Please contact recruiter.';
            }
            
            Candidate__c candidate = candidates[0];
            
            // Generate 6-digit random code
            Integer randomInt = Math.abs(Crypto.getRandomInteger());
            Integer positiveCode = Math.mod(randomInt, 1000000);
            String code = String.valueOf(positiveCode).leftPad(6, '0');
            
            // Save the code temporarily on candidate record
            candidate.Verification_Code__c = code;
            update candidate;
            
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(new String[] { canEmail });
            mail.setCCAddresses(new String[] { recEmail });
            
            // Set a static from address (OWEA)
            mail.setOrgWideEmailAddressId([SELECT Id FROM OrgWideEmailAddress WHERE Address = 'rohan@techwize.com' LIMIT 1].Id);
            
            mail.setSubject('Next Step: Complete Your Screening Exam');
            String examLink = 'https://orgfarm-77d2959080-dev-ed.develop.my.site.com/shortlistingexam';
            String htmlBody = ''
                + '<html><body style="font-family:Arial, sans-serif; color:#333;">'
                + '<p>Hello,</p>'
                + '<p>Thank you for submitting your CV. We have reviewed your application and are pleased to inform you that we’re interested in moving forward with your profile.</p>'
                + '<p>To proceed to the next stage of our selection process, please complete the initial screening exam using the link below:</p>'
                + '<p><a href="' + examLink + '" '
                + 'style="background-color:#1a73e8; color:#fff; padding:10px 18px; text-decoration:none; border-radius:5px; display:inline-block;">'
                + 'Start Screening Exam</a></p>'
                + '<p>Your verification code is: <b>' + code + '</b></p>'
                + '<p>Best regards,<br/>HR Team</p>'
                + '</body></html>';
            mail.setHtmlBody(htmlBody);
            mail.setPlainTextBody(
                'Hello,\n\n' +
                'Thank you for submitting your CV. We have reviewed your application and are pleased to inform you that we’re interested in moving forward with your profile.\n\n' +
                'To proceed to the next stage of our selection process, please complete the initial screening exam using the link below:\n' +
                examLink + '\n\n' +
                'Your verification code is: ' + code + '\n\n' +
                'Best regards,\nHR Team'
            );
            Messaging.sendEmail(new Messaging.SingleEmailMessage[] { mail });
            
            return code;
        } 
        catch (Exception e) 
        {
            System.debug('Error sending verification: ' + e.getMessage());
            throw new AuraHandledException('Failed to send verification code: ' + e.getMessage());
        }
    }
    
    // 0. NEW: Hand the uploaded resume to the browser so pdf.js / mammoth.js can extract text client-side
    @AuraEnabled
    public static Map<String, Object> getResumeFile(Id fileId)
    {
        if (fileId == null)
        {
            throw new AuraHandledException('File Id is required');
        }
        
        List<ContentVersion> versions = [SELECT Id, Title, FileExtension, VersionData, ContentSize FROM ContentVersion 
                                         WHERE ContentDocumentId = :fileId AND IsLatest = true LIMIT 1];
        if (versions.isEmpty())
        {
            throw new AuraHandledException('Uploaded file not found.');
        }
        
        ContentVersion cv = versions[0];
        if (cv.ContentSize > MAX_FILE_BYTES)
        {
            throw new AuraHandledException('Resume is too large. Please upload a file smaller than 2 MB.');
        }
        
        Map<String, Object> result = new Map<String, Object>();
        result.put('base64', EncodingUtil.base64Encode(cv.VersionData));
        result.put('extension', cv.FileExtension == null ? '' : cv.FileExtension.toLowerCase());
        result.put('title', cv.Title);
        return result;
    }
    
    // 1. Create Candidate record + link file + generate and save questions
    //    resumeText is now extracted in the browser (pdf.js / mammoth.js) and passed in.
    @AuraEnabled
    public static Map<String, Object> createCandidateWithFile(Id fileId, String resumeText, String selectedTechnology, String jdId) 
    {
        System.debug(':: selectedTechnology :: ' + selectedTechnology);
        Map<String, Object> responseMap = new Map<String, Object>();
        
        if (fileId == null) 
        {
            throw new AuraHandledException('File Id is required');
        }
        
        if (String.isBlank(resumeText) || resumeText.trim().length() < 30) 
        {
            throw new AuraHandledException('Could not read any text from the resume. If it is a scanned/image PDF, please upload a text-based PDF or DOCX.');
        }
        
        if (resumeText.length() > MAX_RESUME_TEXT)
        {
            resumeText = resumeText.substring(0, MAX_RESUME_TEXT);
        }
        
        // File name for the candidate record (metadata only, no blob needed)
        ContentVersion cv = [SELECT Id, Title, FileExtension FROM ContentVersion 
                             WHERE ContentDocumentId = :fileId AND IsLatest = true LIMIT 1];
        String fileName = cv.Title + '.' + cv.FileExtension.toLowerCase();
        
        // Define regex pattern to find email address
        Pattern emailPattern = Pattern.compile('[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\\.[a-zA-Z]{2,}');
        Matcher emailMatcher = emailPattern.matcher(resumeText);
        String extractedEmail = '';
        
        if (emailMatcher.find()) 
        {
            extractedEmail = emailMatcher.group(0);
        }
        
        System.debug('Extracted Email: ' + extractedEmail);
        
        Technology__c examDuration = [SELECT Id, Name, Number_Of_Questions__c FROM Technology__c WHERE Name = :selectedTechnology LIMIT 1];
        
        Integer numQuestions = (examDuration.Number_Of_Questions__c != null) ? Integer.valueOf(examDuration.Number_Of_Questions__c) : 0;
        
        System.debug('jdId : ' + jdId);
        Job_Description__c jd = [SELECT Id, Name, Min_Experience__c, Max_Experience__c, Education__c, Mandatory_Skills__c, Bonus_Skills__c, Description__c
                                 FROM Job_Description__c WHERE Id = :jdId LIMIT 1];
        
        // Format JD into a single text block
        String jobDescriptionText = formatJobDescription(jd);
        
        // Generate questions BEFORE DML (callout)
        List<String> questions = GeminiQuestionService.generateQuestions(resumeText, numQuestions, jobDescriptionText);
        System.debug('questions generated: ' + questions);
        
        // NOW do DML operations AFTER all callouts are complete
        Candidate__c candidate;
        List<Candidate__c> existingCandidates = [SELECT Id, Name FROM Candidate__c WHERE Candidate_Email__c = :extractedEmail LIMIT 1];
        
        if (!existingCandidates.isEmpty()) 
        {
            candidate = existingCandidates[0];
            System.debug('Existing candidate found: ' + candidate.Id);
            
            // Delete old resume(s)
            List<ContentDocumentLink> oldLinks = [SELECT ContentDocumentId FROM ContentDocumentLink WHERE LinkedEntityId = :candidate.Id];
            
            if (!oldLinks.isEmpty()) 
            {
                List<Id> docIdsToDelete = new List<Id>();
                for (ContentDocumentLink link : oldLinks) 
                {
                    docIdsToDelete.add(link.ContentDocumentId);
                }
                // Delete ContentDocument (which cascades to its ContentVersions)
                delete [SELECT Id FROM ContentDocument WHERE Id IN :docIdsToDelete];
                System.debug('Deleted old resumes for candidate.');
            }
            
            // Link the new resume file
            ContentDocumentLink newLink = new ContentDocumentLink(
                ContentDocumentId = fileId,
                LinkedEntityId = candidate.Id,
                ShareType = 'V',
                Visibility = 'AllUsers'
            );
            insert newLink;
            
            // Update resume file name + text
            candidate.Resume_File_Name__c = fileName;
            candidate.Techwize_HR360__Resume_Text__c = resumeText;
            update candidate;
        } 
        else 
        {
            candidate = new Candidate__c(Candidate_Email__c = extractedEmail, Resume_File_Name__c = fileName, Technology_Name__c = selectedTechnology, 
                                         Job_Description__c = jdId, Techwize_HR360__Resume_Text__c = resumeText);
            insert candidate;
            
            ContentDocumentLink cdl = new ContentDocumentLink(ContentDocumentId = fileId, LinkedEntityId = candidate.Id, ShareType = 'V', Visibility = 'AllUsers');
            insert cdl;
        }
        
        System.debug('candidateId: ' + candidate.Id);
        
        // Automatically save questions with empty answers
        saveGeneratedQuestions(candidate.Id, questions);
        
        responseMap.put('status', 'success');
        responseMap.put('candidateId', candidate.Id);
        responseMap.put('message', 'Resume uploaded and ' + questions.size() + ' questions saved successfully');
        
        return responseMap;
    }
    
    private static String formatJobDescription(Job_Description__c jd) 
    {
        List<String> jdParts = new List<String>();
        
        if (String.isNotBlank(jd.Name)) 
        {
            jdParts.add('Role: ' + jd.Name);
        }
        
        if (jd.Min_Experience__c != null) 
        {
            jdParts.add('Minimum Experience: ' + jd.Min_Experience__c + ' years');
        }
        
        if (jd.Max_Experience__c != null) 
        {
            jdParts.add('Maximum Experience: ' + jd.Max_Experience__c + ' years');
        }
        
        if (String.isNotBlank(jd.Education__c)) 
        {
            jdParts.add('Education Required: ' + jd.Education__c);
        }
        
        if (String.isNotBlank(jd.Mandatory_Skills__c)) 
        {
            jdParts.add('\nMandatory Skills:\n' + jd.Mandatory_Skills__c);
        }
        
        if (String.isNotBlank(jd.Bonus_Skills__c)) 
        {
            jdParts.add('\nBonus Skills:\n' + jd.Bonus_Skills__c);
        }
        
        if (String.isNotBlank(jd.Description__c)) 
        {
            jdParts.add('\nJob Description:\n' + jd.Description__c);
        }
        
        return String.join(jdParts, '\n');
    }
    
    // Helper method to save generated questions automatically
    private static void saveGeneratedQuestions(Id candidateId, List<String> questions) 
    {
        System.debug('@#@ candidateId : ' + candidateId);
        System.debug('@#@ questions : ' + questions);
        
        if (candidateId == null || questions == null || questions.isEmpty()) 
        {
            return;
        }
        
        List<Question_Answer__c> records = new List<Question_Answer__c>();
        for (String question : questions) 
        {
            records.add(new Question_Answer__c(Candidate__c = candidateId,Question__c  = question,Answer__c    = ''));
        }
        
        System.debug('@#@ records : ' + records.size());
        
        if (!records.isEmpty()) 
        {
            insert records;
            System.debug('Saved ' + records.size() + ' questions to Question_Answer__c');
        }
    }
    
    @AuraEnabled
    public static Map<String,Object> sendEmailToCandidate(Id candidateId) 
    {
        List<Candidate__c> detailCandidates = [SELECT Id, Name,Candidate_Email__c, Job_Description__r.Recruiter_Name__r.Email FROM Candidate__c WHERE Id = :candidateId LIMIT 1];
        
        Map<String, Object> responseMap = new Map<String, Object>();
        if(!detailCandidates.isEmpty())
        {
            sendVerificationCode(detailCandidates[0].Candidate_Email__c, detailCandidates[0].Job_Description__r.Recruiter_Name__r.Email);
            
            responseMap.put('status', 'success');
            responseMap.put('message', 'Email successfully sent to the candidate on email id : ' + detailCandidates[0].Candidate_Email__c);
            
            return responseMap;
        }
        
        responseMap.put('status', 'failure');
        responseMap.put('message', 'No candidate found.');
        
        return responseMap;
    }
    
    @AuraEnabled
    public static Map<String, Object> reGenerateQuestions(Id candidateId)
    {
        Map<String, Object> responseMap = new Map<String, Object>();
        
        try
        {
            Candidate__c candidate = [SELECT Id, Candidate_Email__c, Resume_File_Name__c, Techwize_HR360__Resume_Text__c, Technology_Name__c, Job_Description__c, 
                                      Job_Description__r.Technology__r.Name, Job_Description__r.Technology__r.Number_Of_Questions__c
                                      FROM Candidate__c WHERE Id = :candidateId LIMIT 1];
            
            // Resume text is stored at upload time (extraction now happens in the browser)
            if (String.isBlank(candidate.Techwize_HR360__Resume_Text__c))
            {
                throw new AuraHandledException('No stored resume text for this candidate. Please re-upload the resume.');
            }
            
            Job_Description__c jd = [SELECT Id, Name, Min_Experience__c, Max_Experience__c, Education__c, Mandatory_Skills__c, Bonus_Skills__c, Description__c
                                     FROM Job_Description__c
                                     WHERE Id = :candidate.Job_Description__c
                                     LIMIT 1];
            
            // Determine number of questions from Technology
            Integer numQuestions = (candidate.Job_Description__r.Technology__r.Number_Of_Questions__c != null)
                ? Integer.valueOf(candidate.Job_Description__r.Technology__r.Number_Of_Questions__c)
                : 10;
            
            // Format JD and generate new questions (callout BEFORE DML)
            String jobDescriptionText = formatJobDescription(jd);
            List<String> newQuestions = GeminiQuestionService.generateQuestions(candidate.Techwize_HR360__Resume_Text__c, numQuestions, jobDescriptionText);
            
            saveGeneratedQuestions(candidateId, newQuestions);
            
            responseMap.put('status', 'success');
            responseMap.put('message', newQuestions.size() + ' questions re-generated successfully.');
        }
        catch (Exception e)
        {
            System.debug('reGenerateQuestions Error: ' + e.getMessage());
            if (e instanceof AuraHandledException) 
            {
                throw e;
            }
            
            throw new AuraHandledException('Error re-generating questions: ' + e.getMessage());
        }
        
        return responseMap;
    }
    
    @AuraEnabled
    public static void saveQnA(String candidateId, String technology, String answersList, String recruiterEmail) 
    {
        try {
            List<QuestionsAnswerWrapper> responseWrapper = (List<QuestionsAnswerWrapper>) JSON.deserialize(answersList, List<QuestionsAnswerWrapper>.class);
            if(responseWrapper.size() > 0) 
            {
                List<Question_Answer__c> qAnsToUpdate = new List<Question_Answer__c>();
                for (QuestionsAnswerWrapper ele : responseWrapper) 
                {
                    Question_Answer__c qA = new Question_Answer__c(
                        Id = ele.id,
                        Question__c = ele.question,
                        Answer__c = ele.answer,
                        Is_Answered__c = (String.isNotBlank(ele.answer) ? true : false)
                    );
                    qAnsToUpdate.add(qA);
                }
                if(!qAnsToUpdate.isEmpty()) 
                {
                    update qAnsToUpdate;
                }
                
                Candidate__c cand = new Candidate__c(Id = candidateId, Test_Status__c = 'Submitted');
                update cand;
                
                Candidate__c candidate = [SELECT Id, Name, Candidate_Email__c FROM Candidate__c WHERE Id = :candidateId LIMIT 1];
                sendEmailToRecruiter(candidate, technology, responseWrapper, recruiterEmail);
            }
        } 
        catch (Exception e) 
        {
            throw new AuraHandledException(e.getMessage());
        }
    }
    
    private static void sendEmailToRecruiter(Candidate__c candidate, String technology, List<QuestionsAnswerWrapper> answers, String recruiterEmail) {
        try {
            Messaging.SingleEmailMessage mail = new Messaging.SingleEmailMessage();
            mail.setToAddresses(new String[] { recruiterEmail });
            mail.setSubject('Exam Submitted - ' + candidate.Name + ' (' + technology + ')');
            
            // Build email body
            String emailBody = '<html><body style="font-family: Arial, sans-serif; color: #333;">';
            emailBody += '<div style="max-width: 700px; margin: 0 auto; padding: 20px; border: 1px solid #ddd; border-radius: 8px;">';
            
            // Header
            emailBody += '<h2 style="color: #0070d2; border-bottom: 2px solid #0070d2; padding-bottom: 10px;">Exam Submission Notification</h2>';
            
            // Candidate Information
            emailBody += '<div style="background-color: #f4f6f9; padding: 15px; border-radius: 5px; margin: 20px 0;">';
            emailBody += '<h3 style="margin-top: 0; color: #0070d2;">Candidate Details</h3>';
            emailBody += '<table style="width: 100%; border-collapse: collapse;">';
            emailBody += '<tr><td style="padding: 8px 0; font-weight: bold; width: 150px;">Name:</td><td>' + candidate.Name + '</td></tr>';
            emailBody += '<tr><td style="padding: 8px 0; font-weight: bold;">Email:</td><td>' + (String.isNotBlank(candidate.Candidate_Email__c) ? candidate.Candidate_Email__c : 'N/A') + '</td></tr>';
            emailBody += '<tr><td style="padding: 8px 0; font-weight: bold;">Technology:</td><td>' + technology + '</td></tr>';
            emailBody += '<tr><td style="padding: 8px 0; font-weight: bold;">Status:</td><td><span style="color: #2e844a; font-weight: bold;">Submitted</span></td></tr>';
            emailBody += '<tr><td style="padding: 8px 0; font-weight: bold;">Total Questions:</td><td>' + answers.size() + '</td></tr>';
            emailBody += '</table>';
            emailBody += '</div>';
            
            // Footer
            emailBody += '<div style="margin-top: 30px; padding-top: 20px; border-top: 1px solid #ddd; text-align: center; color: #666;">';
            emailBody += '<p style="margin: 5px 0;">This is an automated notification from the Recruitment System.</p>';
            emailBody += '</div>';
            
            emailBody += '</div></body></html>';
            
            mail.setHtmlBody(emailBody);
            
            // Send email
            Messaging.sendEmail(new Messaging.SingleEmailMessage[] { mail });
            
        } 
        catch (Exception e) 
        {
            System.debug('Error sending email: ' + e.getMessage());
            // Don't throw exception to prevent blocking the main process
        }
    }
    
    @AuraEnabled(cacheable=true)
    public static List<Technology__c> getExamDuration()
    {
        try 
        {
            return [SELECT Id, Name, Duration__c FROM Technology__c];
        } 
        catch (Exception e) 
        {
            throw new AuraHandledException(e.getMessage());
        }
    }
    
    @AuraEnabled
    public static CandidateWrapper getCandidateDetails(String email)
    {
        try 
        {
            System.debug('Running as user: ' + UserInfo.getUserName() + ' | Id: ' + UserInfo.getUserId());
            Candidate__c candidate = [SELECT Id, Candidate_Email__c, Job_Description__r.Exam_Duration_In_Minutes__c
                                      , Job_Description__r.Technology__r.Name, Job_Description__r.Technology__r.Duration__c, Job_Description__r.Recruiter_Name__r.Email
                                      FROM Candidate__c 
                                      WHERE Candidate_Email__c =: email LIMIT 1];
            
            if(candidate != null) 
            {
                List<Question_Answer__c> qAns = [SELECT Id, Name, Question__c, Answer__c FROM Question_Answer__c WHERE Candidate__c =: candidate.Id ORDER BY Name];
                
                CandidateWrapper wrapper = new CandidateWrapper();
                wrapper.candidateId = candidate.Id;
                wrapper.candidateEmail = candidate.Candidate_Email__c;
                wrapper.technologyName = candidate.Job_Description__r.Technology__r.Name;
                wrapper.recruiterEmail = candidate.Job_Description__r.Recruiter_Name__r.Email;
                
                wrapper.examTiming = String.valueOf(candidate.Job_Description__r.Exam_Duration_In_Minutes__c);
                if(string.isEmpty(wrapper.examTiming))
                {
                    wrapper.examTiming = String.valueOf(candidate.Job_Description__r.Technology__r.Duration__c);
                }
                
                wrapper.qAnDetails = new List<QuestionsAnswerWrapper>();
                
                for (Question_Answer__c qa : qAns) 
                {
                    QuestionsAnswerWrapper qWrap = new QuestionsAnswerWrapper();
                    qWrap.Id = qa.Id;
                    qWrap.question = qa.Question__c;
                    qWrap.answer = qa.Answer__c;
                    wrapper.qAnDetails.add(qWrap);
                }
                return wrapper;
            } 
            else 
            {
                throw new AuraHandledException('No candidate found with this email. Please contact recruiter.');
            }
        } 
        catch (Exception e) 
        {
            throw new AuraHandledException(e.getMessage());
        }
    }
    
    public class CandidateWrapper 
    {
        @AuraEnabled public Id candidateId { get; set; }
        @AuraEnabled public String candidateEmail { get; set; }
        @AuraEnabled public String technologyName { get; set; }
        @AuraEnabled public String examTiming { get; set; }
        @AuraEnabled public String recruiterEmail { get; set; }
        @AuraEnabled public List<QuestionsAnswerWrapper> qAnDetails { get;set; }
    }
    
    public class QuestionsAnswerWrapper 
    {
        @AuraEnabled public string id { get;set; }
        @AuraEnabled public string question { get;set; }
        @AuraEnabled public string answer { get;set; }
    }
}