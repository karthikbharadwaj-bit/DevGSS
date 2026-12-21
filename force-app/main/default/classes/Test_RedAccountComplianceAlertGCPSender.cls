@IsTest
private class Test_RedAccountComplianceAlertGCPSender {
  private static final String SERVICE_HOST = 'https://service.example.invalid';
  private static final String TOKEN_URL = SERVICE_HOST + '/token';
  private static final String NOTIFICATION_ENDPOINT =
    SERVICE_HOST + '/api/v1/red_account_compliance_alert';
  private static final String SERVICE_ACCOUNT = 'service@example.invalid';
  private static final String SIGNING_CERTIFICATE = 'privatekey';
  private static final String ID_TOKEN = 'identity-token';
  private static final String RUN_ID = 'run-1';
  private static final String KEY_SENT = 'csm-1:2026-12-07';
  private static final String KEY_DUPLICATE = 'csm-2:2026-12-07';
  private static final String KEY_FAILED = 'csm-3:2026-12-07';
  private static final String KEY_MISSING = 'csm-4:2026-12-07';
  private static final String KEY_QUEUED = 'csm-5:2026-12-07';
  private static final String ERROR_CODE = 'CMN-102';
  private static final String ERROR_TEXT = 'RingCentral cannot message this recipient: no RingCentral user for this email.';
  private static final String UNAVAILABLE_BODY = 'Service Unavailable';

  @TestSetup
  static void testData() {
    new SObjectBuilder(GCP_Endpoint_Settings__c.SObjectType)
      .setField(
        GCP_Endpoint_Settings__c.SetupOwnerId,
        UserInfo.getOrganizationId()
      )
      .setField(
        GCP_Endpoint_Settings__c.Service_Account_Email__c,
        SERVICE_ACCOUNT
      )
      .setField(GCP_Endpoint_Settings__c.Identity_Token_URL__c, TOKEN_URL)
      .setField(
        GCP_Endpoint_Settings__c.Certificate_Name__c,
        SIGNING_CERTIFICATE
      )
      .setField(GCP_Endpoint_Settings__c.Cloud_Run_Endpoint__c, SERVICE_HOST)
      .setField(
        GCP_Endpoint_Settings__c.Red_Account_Compliance_Alert_Endpoint__c,
        NOTIFICATION_ENDPOINT
      )
      .create();
  }

  private static RedAccountComplianceCardBuilder.NotificationBatch batch() {
    List<RedAccountComplianceCardBuilder.Notification> notifications = new List<RedAccountComplianceCardBuilder.Notification>();
    for (
      String key : new List<String>{
        KEY_SENT,
        KEY_DUPLICATE,
        KEY_FAILED,
        KEY_MISSING,
        KEY_QUEUED
      }
    ) {
      RedAccountComplianceCardBuilder.Notification notification = new RedAccountComplianceCardBuilder.Notification();
      notification.idempotencyKey = key;
      notifications.add(notification);
    }
    return new RedAccountComplianceCardBuilder.NotificationBatch(
      RUN_ID,
      notifications
    );
  }

  @IsTest
  static void shouldMapResultsWhenGcpAcceptsTheBatch() {
    GcpMock mock = new GcpMock(
      200,
      JSON.serialize(
        new Map<String, Object>{
          'runId' => RUN_ID,
          'results' => new List<Object>{
            new Map<String, Object>{
              'idempotencyKey' => KEY_SENT,
              'status' => 'SENT'
            },
            new Map<String, Object>{
              'idempotencyKey' => KEY_DUPLICATE,
              'status' => 'duplicate'
            },
            new Map<String, Object>{
              'idempotencyKey' => KEY_FAILED,
              'status' => 'FAILED',
              'errorCode' => ERROR_CODE,
              'message' => ERROR_TEXT
            },
            new Map<String, Object>{ 'status' => 'SENT' },
            new Map<String, Object>{
              'idempotencyKey' => KEY_QUEUED,
              'status' => 'QUEUED'
            }
          }
        }
      )
    );
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    RedAccountComplianceAlertSendResult result = new RedAccountComplianceAlertGCPSender()
      .send(batch());
    Test.stopTest();

    String statusMessage = 'Each idempotency key must map to its GCP status; a missing key or QUEUED means RETRY.';
    String requestMessage = 'The batch must be posted as JSON to the Red Account Compliance endpoint with the ID token.';
    Assert.isTrue(result.isAccepted, statusMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_SENT,
      result.statusFor(KEY_SENT),
      statusMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_DUPLICATE,
      result.statusFor(KEY_DUPLICATE),
      statusMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_FAILED,
      result.statusFor(KEY_FAILED),
      statusMessage
    );
    Assert.areEqual(ERROR_CODE, result.errorCodeFor(KEY_FAILED), statusMessage);
    Assert.areEqual(ERROR_TEXT, result.messageFor(KEY_FAILED), statusMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_RETRY,
      result.statusFor(KEY_MISSING),
      statusMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_RETRY,
      result.statusFor(KEY_QUEUED),
      statusMessage
    );
    Assert.areEqual(
      NOTIFICATION_ENDPOINT,
      mock.notificationRequest.getEndpoint(),
      requestMessage
    );
    Assert.areEqual(
      'Bearer ' + ID_TOKEN,
      mock.notificationRequest.getHeader('Authorization'),
      requestMessage
    );
    Map<String, Object> sentBody = (Map<String, Object>) JSON.deserializeUntyped(
      mock.notificationRequest.getBody()
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.SCHEMA_VERSION,
      sentBody.get('schemaVersion'),
      requestMessage
    );
    Assert.areEqual(RUN_ID, sentBody.get('runId'), requestMessage);
    Assert.areEqual(
      5,
      ((List<Object>) sentBody.get('notifications')).size(),
      requestMessage
    );
  }

  @IsTest
  static void shouldReturnRetryWhenGcpRespondsWithError() {
    Test.setMock(HttpCalloutMock.class, new GcpMock(503, UNAVAILABLE_BODY));

    Test.startTest();
    RedAccountComplianceAlertSendResult result = new RedAccountComplianceAlertGCPSender()
      .send(batch());
    Test.stopTest();

    String errorMessage = 'A non-2xx response must not be accepted and every key must be retried.';
    Assert.isFalse(result.isAccepted, errorMessage);
    Assert.areEqual(503, result.statusCode, errorMessage);
    Assert.isTrue(result.error.contains(UNAVAILABLE_BODY), errorMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_RETRY,
      result.statusFor(KEY_SENT),
      errorMessage
    );
  }

  @IsTest
  static void shouldReturnRetryWhenResponseHasNoResults() {
    Test.setMock(
      HttpCalloutMock.class,
      new GcpMock(
        200,
        JSON.serialize(new Map<String, Object>{ 'runId' => RUN_ID })
      )
    );

    Test.startTest();
    RedAccountComplianceAlertSendResult result = new RedAccountComplianceAlertGCPSender()
      .send(batch());
    Test.stopTest();

    String missingMessage = 'A 2xx response without results must not be accepted.';
    Assert.isFalse(result.isAccepted, missingMessage);
    Assert.isNotNull(result.error, missingMessage);
  }

  @IsTest
  static void shouldReturnRetryWhenCalloutTimesOut() {
    GcpMock mock = new GcpMock(200, null);
    mock.isTimeout = true;
    Test.setMock(HttpCalloutMock.class, mock);

    Test.startTest();
    RedAccountComplianceAlertSendResult result = new RedAccountComplianceAlertGCPSender()
      .send(batch());
    Test.stopTest();

    String timeoutMessage = 'A callout exception must be caught and reported as an error.';
    Assert.isFalse(result.isAccepted, timeoutMessage);
    Assert.isTrue(
      result.error.contains(CalloutException.class.getName()),
      timeoutMessage
    );
  }

  private class GcpMock implements HttpCalloutMock {
    private final Integer statusCode;
    private final String body;
    private Boolean isTimeout = false;
    private HttpRequest notificationRequest;

    private GcpMock(Integer statusCode, String body) {
      this.statusCode = statusCode;
      this.body = body;
    }

    public HttpResponse respond(HttpRequest request) {
      HttpResponse response = new HttpResponse();
      if (request.getEndpoint() == TOKEN_URL) {
        response.setStatusCode(200);
        response.setBody(
          JSON.serialize(new Map<String, Object>{ 'id_token' => ID_TOKEN })
        );
        return response;
      }
      notificationRequest = request;
      if (isTimeout) {
        throw new CalloutException('Read timed out');
      }
      response.setStatusCode(statusCode);
      response.setBody(body);
      return response;
    }
  }
}
