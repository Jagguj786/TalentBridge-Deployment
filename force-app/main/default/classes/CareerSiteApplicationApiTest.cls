@isTest
private class CareerSiteApplicationApiTest {

    private class ScoreMock implements HttpCalloutMock {
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(200);
            res.setBody('{"score": 87.5}');
            return res;
        }
    }

    private static Integer lastStatus;

    private static Map<String, Object> callApiRaw(String body) {
        RestRequest req = new RestRequest();
        req.requestURI = '/services/apexrest/CareerSite/Applications/';
        req.httpMethod = 'POST';
        req.requestBody = Blob.valueOf(body);
        RestContext.request = req;
        RestContext.response = new RestResponse();
        CareerSiteApplicationApi.submitApplication();
        lastStatus = RestContext.response.statusCode;
        return (Map<String, Object>) JSON.deserializeUntyped(
            RestContext.response.responseBody.toString());
    }

    private static Map<String, Object> callApi(Map<String, Object> payload) {
        return callApiRaw(JSON.serialize(payload));
    }

    private static Job_Requisition__c createRequisition(String status) {
        Job_Requisition__c r = new Job_Requisition__c(
            Title__c = 'API Test Req', Status__c = status, Openings__c = 1,
            Hiring_Manager__c = UserInfo.getUserId());
        insert r;
        return r;
    }

    private static Map<String, Object> validPayload(Id reqId) {
        return new Map<String, Object>{
            'email' => 'jane.doe@example.com',
            'firstName' => 'Jane',
            'lastName' => 'Doe',
            'phone' => '555-0100',
            'source' => 'Career Site',
            'requisitionId' => String.valueOf(reqId)
        };
    }

    @isTest
    static void testCreatesCandidateAndApplication() {
        Job_Requisition__c req = createRequisition('Open');
        Test.setMock(HttpCalloutMock.class, new ScoreMock());

        Test.startTest();
        Map<String, Object> res = callApi(validPayload(req.Id));
        Test.stopTest();

        System.assertEquals(201, lastStatus);
        System.assertEquals(true, res.get('success'));
        List<Candidate__c> cands = [
            SELECT Id, Source__c, Resume_Score__c FROM Candidate__c
            WHERE Email__c = 'jane.doe@example.com'];
        System.assertEquals(1, cands.size());
        System.assertEquals('Career Site', cands[0].Source__c);
        System.assertEquals(87.5, cands[0].Resume_Score__c, 'Queueable should have scored the candidate');
        List<Job_Application__c> apps = [
            SELECT Status__c FROM Job_Application__c WHERE Candidate__c = :cands[0].Id];
        System.assertEquals(1, apps.size());
        System.assertEquals('New', apps[0].Status__c);
    }

    @isTest
    static void testReusesExistingCandidate() {
        Job_Requisition__c req = createRequisition('Open');
        insert new Candidate__c(Last_Name__c = 'Old', Email__c = 'jane.doe@example.com');
        Test.setMock(HttpCalloutMock.class, new ScoreMock());

        Test.startTest();
        callApi(validPayload(req.Id));
        Test.stopTest();

        System.assertEquals(201, lastStatus);
        List<Candidate__c> cands = [
            SELECT Last_Name__c FROM Candidate__c WHERE Email__c = 'jane.doe@example.com'];
        System.assertEquals(1, cands.size(), 'Upsert must not create a second candidate');
        System.assertEquals('Doe', cands[0].Last_Name__c);
    }

    @isTest
    static void testDuplicateApplicationReturns409() {
    JobApplicationService.skipScoring = true;   // no Queueable, so no callout after the rollback
    Job_Requisition__c req = createRequisition('Open');

    callApi(validPayload(req.Id));
    Integer first = lastStatus;
    callApi(validPayload(req.Id));
    Integer second = lastStatus;

    System.assertEquals(201, first);
    System.assertEquals(409, second);
    System.assertEquals(1, [SELECT COUNT() FROM Job_Application__c WHERE Job_Requisition__c = :req.Id]);
    }

    @isTest
    static void testMissingEmailReturns400() {
        Job_Requisition__c req = createRequisition('Open');
        Map<String, Object> payload = validPayload(req.Id);
        payload.remove('email');
        callApi(payload);
        System.assertEquals(400, lastStatus);
        System.assertEquals(0, [SELECT COUNT() FROM Job_Application__c]);
    }

    @isTest
    static void testInvalidAndEmptyBodyReturn400() {
        callApiRaw('{not json');
        System.assertEquals(400, lastStatus);
        callApiRaw('');
        System.assertEquals(400, lastStatus);
    }

    @isTest
    static void testUnknownRequisitionReturns404() {
        Job_Requisition__c req = createRequisition('Open');
        Id deletedId = req.Id;
        delete req;
        callApi(validPayload(deletedId));
        System.assertEquals(404, lastStatus);
    }

    @isTest
    static void testNonOpenRequisitionReturns422() {
        Job_Requisition__c req = createRequisition('Draft');
        callApi(validPayload(req.Id));
        System.assertEquals(422, lastStatus);
    }

    @isTest
    static void testWrongObjectIdReturns400() {
        Candidate__c c = new Candidate__c(Last_Name__c = 'X', Email__c = 'x@example.com');
        insert c;
        callApi(validPayload(c.Id));
        System.assertEquals(400, lastStatus);
    }
}