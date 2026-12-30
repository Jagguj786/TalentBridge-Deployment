@isTest
private class ResumeScoringQueueableTest {

    private class MockScoreResponse implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"score": 87.5}');
            return res;
        }
    }

    @isTest
    static void testResumeScoring() {
        Candidate__c cand = new Candidate__c(Last_Name__c = 'Scored', Email__c = 'scored@test.com');
        insert cand;

        Test.setMock(HttpCalloutMock.class, new MockScoreResponse());
        Test.startTest();
        System.enqueueJob(new ResumeScoringQueueable(new Set<Id>{ cand.Id }));
        Test.stopTest();

        Candidate__c updated = [SELECT Resume_Score__c FROM Candidate__c WHERE Id = :cand.Id];
        System.assertEquals(87.5, updated.Resume_Score__c);
    }
}