@RestResource(urlMapping='/CareerSite/Applications/*')
global with sharing class CareerSiteApplicationApi {
    
    private static final String LOG_PREFIX = '[CareerSiteApplicationApi] ';
    private static final Pattern EMAIL_PATTERN =
        Pattern.compile('^[A-Za-z0-9._%+\\-]+@[A-Za-z0-9.\\-]+\\.[A-Za-z]{2,}$');

    public class ApplicationRequest {
        public String email;
        public String firstName;
        public String lastName;
        public String phone;
        public String source;
        public String requisitionId;
    }

    public class ApplicationResponse {
        public Boolean success;
        public String message;
        public Id candidateId;
        public Id applicationId;
    }

    @HttpPost
    global static void submitApplication() {
        System.debug(LoggingLevel.INFO, LOG_PREFIX + 'POST received');
        try {
            String raw = RestContext.request.requestBody == null
                ? null : RestContext.request.requestBody.toString();
            if (String.isBlank(raw)) {
                respond(400, false, 'Request body is required', null, null);
                return;
            }

            ApplicationRequest data;
            try {
                data = (ApplicationRequest) JSON.deserialize(raw, ApplicationRequest.class);
            } catch (Exception e) {
                System.debug(LoggingLevel.WARN, LOG_PREFIX + 'Invalid JSON: ' + e.getMessage());
                respond(400, false, 'Invalid JSON body', null, null);
                return;
            }

            String validationError = validate(data);
            if (validationError != null) {
                System.debug(LoggingLevel.WARN, LOG_PREFIX + 'Validation failed: ' + validationError);
                respond(400, false, validationError, null, null);
                return;
            }

            // Requisition checks
            Id reqId;
            try {
                reqId = Id.valueOf(data.requisitionId);
            } catch (Exception e) {
                respond(400, false, 'requisitionId is not a valid Salesforce Id', null, null);
                return;
            }
            if (reqId.getSObjectType() != Job_Requisition__c.SObjectType) {
                respond(400, false, 'requisitionId must be a Job Requisition Id', null, null);
                return;
            }
            List<Job_Requisition__c> reqs = [
                SELECT Id, Status__c FROM Job_Requisition__c WHERE Id = :reqId LIMIT 1
            ];
            if (reqs.isEmpty()) {
                System.debug(LoggingLevel.WARN, LOG_PREFIX + 'Requisition not found: ' + reqId);
                respond(404, false, 'Requisition not found', null, null);
                return;
            }
            if (reqs[0].Status__c != 'Open') {
                System.debug(LoggingLevel.WARN, LOG_PREFIX + 'Requisition not open, status=' + reqs[0].Status__c);
                respond(422, false, 'Requisition is not open for applications', null, null);
                return;
            }

            // Candidate: upsert by Email__c (External ID). Only set optional fields when
            // provided, so repeat applicants do not have existing values blanked out.
            Savepoint sp = Database.setSavepoint();

            Candidate__c cand = new Candidate__c(
                Email__c = data.email.trim(),
                Last_Name__c = data.lastName.trim(),
                Source__c = String.isBlank(data.source) ? 'Career Site' : data.source
            );
            if (String.isNotBlank(data.firstName)) cand.First_Name__c = data.firstName.trim();
            if (String.isNotBlank(data.phone)) cand.Phone__c = data.phone.trim();

            Database.UpsertResult ur = Database.upsert(cand, Candidate__c.Email__c, false);
            if (!ur.isSuccess()) {
                String msg = ur.getErrors()[0].getMessage();
                System.debug(LoggingLevel.ERROR, LOG_PREFIX + 'Candidate upsert failed: ' + msg);
                respond(400, false, 'Candidate could not be saved: ' + msg, null, null);
                return;
            }
            System.debug(LoggingLevel.INFO, LOG_PREFIX + 'Candidate ' + ur.getId()
                + (ur.isCreated() ? ' created' : ' already existed (updated)'));

            // Application: the Phase 6 trigger blocks duplicates and enqueues scoring
            Job_Application__c app = new Job_Application__c(
                Candidate__c = ur.getId(),
                Job_Requisition__c = reqId,
                Status__c = 'New'
            );
            Database.SaveResult sr = Database.insert(app, false);
            if (!sr.isSuccess()) {
                String msg = sr.getErrors()[0].getMessage();
                Database.rollback(sp);
                Integer code = msg.containsIgnoreCase('already has an active application') ? 409 : 400;
                System.debug(LoggingLevel.WARN, LOG_PREFIX + 'Application insert failed (' + code + '): ' + msg);
                respond(code, false, msg, null, null);
                return;
            }

            System.debug(LoggingLevel.INFO, LOG_PREFIX + 'Application created: ' + app.Id);
            respond(201, true, 'Application created', ur.getId(), app.Id);

        } catch (Exception e) {
            System.debug(LoggingLevel.ERROR, LOG_PREFIX + 'Unexpected error: ' + e.getMessage()
                + ' | ' + e.getStackTraceString());
            respond(500, false, 'Unexpected server error', null, null);
        }
    }

    private static String validate(ApplicationRequest data) {
        if (data == null) return 'Request body is required';
        if (String.isBlank(data.email)) return 'email is required';
        if (!EMAIL_PATTERN.matcher(data.email.trim()).matches()) return 'email is not valid';
        if (String.isBlank(data.lastName)) return 'lastName is required';
        if (String.isBlank(data.requisitionId)) return 'requisitionId is required';
        return null;
    }

    private static void respond(Integer statusCode, Boolean success, String message,
                                Id candidateId, Id applicationId) {
        ApplicationResponse body = new ApplicationResponse();
        body.success = success;
        body.message = message;
        body.candidateId = candidateId;
        body.applicationId = applicationId;

        RestContext.response.statusCode = statusCode;
        RestContext.response.addHeader('Content-Type', 'application/json');
        RestContext.response.responseBody = Blob.valueOf(JSON.serialize(body, true));
        System.debug(LoggingLevel.INFO, LOG_PREFIX + 'Responding ' + statusCode + ': ' + message);
    }
}