@isTest
private class JobApplicationServiceTest {

    private class ScoreMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"score": 87.5}');
            return res;
        }
    }

    @isTest
    static void testDuplicateApplicationBlocked() {
        JobApplicationService.skipScoring = true; // no Queueable, so no callout
        Job_Requisition__c req = new Job_Requisition__c(Title__c = 'Apex Dev', Status__c = 'Draft', Openings__c = 1);
        insert req;
        Candidate__c cand = new Candidate__c(Last_Name__c = 'Test', Email__c = 'a@test.com');
        insert cand;
        insert new Job_Application__c(Candidate__c = cand.Id, Job_Requisition__c = req.Id, Status__c = 'New');

        Job_Application__c dupe = new Job_Application__c(
            Candidate__c = cand.Id, Job_Requisition__c = req.Id, Status__c = 'New'
        );

        Test.startTest();
        Database.SaveResult result = Database.insert(dupe, false);
        Test.stopTest();

        System.assert(!result.isSuccess(), 'Duplicate application should have been blocked');
        System.debug(LoggingLevel.INFO, '[JobApplicationServiceTest] Duplicate blocked: '
            + result.getErrors()[0].getMessage());
    }

    @isTest
    static void testRejectionCancelsPendingInterviews() {
        JobApplicationService.skipScoring = true; // no Queueable, so no callout
        Job_Requisition__c req = new Job_Requisition__c(Title__c = 'QA', Status__c = 'Draft', Openings__c = 1);
        insert req;
        Candidate__c cand = new Candidate__c(Last_Name__c = 'Tester', Email__c = 'b@test.com');
        insert cand;
        Job_Application__c app = new Job_Application__c(
            Candidate__c = cand.Id, Job_Requisition__c = req.Id, Status__c = 'Interviewing'
        );
        insert app;
        Interview__c interview = new Interview__c(
            Job_Application__c = app.Id, Outcome__c = 'Pending',
            Scheduled__c = DateTime.now().addDays(1), Interviewer__c = UserInfo.getUserId()
        );
        insert interview;

        Test.startTest();
        // Update only the fields that change
        update new Job_Application__c(Id = app.Id, Status__c = 'Rejected', Rejection_Reason__c = 'Not a Fit');
        Test.stopTest();

        Interview__c updated = [SELECT Outcome__c FROM Interview__c WHERE Id = :interview.Id];
        System.assertEquals('Fail', updated.Outcome__c, 'Pending interview should be cancelled on rejection');
    }

    @isTest
    static void testApplicationInsertEnqueuesResumeScoring() {
        // Scoring stays ON here, so the callout needs a mock
        Job_Requisition__c req = new Job_Requisition__c(Title__c = 'Scoring', Status__c = 'Draft', Openings__c = 1);
        insert req;
        Candidate__c cand = new Candidate__c(Last_Name__c = 'Scored', Email__c = 'c@test.com');
        insert cand;

        Test.setMock(HttpCalloutMock.class, new ScoreMock());
        Test.startTest();
        insert new Job_Application__c(Candidate__c = cand.Id, Job_Requisition__c = req.Id, Status__c = 'New');
        Test.stopTest(); // the Queueable runs here, using the mock

        Candidate__c updated = [SELECT Resume_Score__c FROM Candidate__c WHERE Id = :cand.Id];
        System.assertEquals(87.5, updated.Resume_Score__c, 'Trigger should have enqueued the scoring job');
    }
}