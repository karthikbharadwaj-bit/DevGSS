@IsTest
private class Test_RedAccountComplianceAlertSendResult {
  private static final String KEY = '005000000000001AAA:2026-12-07';
  private static final String MISSING_KEY = '005000000000002AAA:2026-12-07';
  private static final String ERROR_CODE = 'NO_GLIP_ACCOUNT';
  private static final String ERROR_TEXT = 'RingCentral cannot message this recipient.';

  private static RedAccountComplianceAlertSendResult acceptedWith(
    String status
  ) {
    RedAccountComplianceAlertSendResult result = new RedAccountComplianceAlertSendResult();
    result.isAccepted = true;
    RedAccountComplianceAlertSendResult.ItemResult item = new RedAccountComplianceAlertSendResult.ItemResult();
    item.idempotencyKey = KEY;
    item.status = status;
    item.errorCode = ERROR_CODE;
    item.message = ERROR_TEXT;
    result.keyToResult.put(KEY, item);
    return result;
  }

  @IsTest
  static void shouldNormaliseKnownStatusesWhenAccepted() {
    Test.startTest();
    String duplicate = acceptedWith(' duplicate ').statusFor(KEY);
    String failed = acceptedWith('FAILED').statusFor(KEY);
    Test.stopTest();

    String statusMessage = 'Known statuses must be trimmed and upper-cased.';
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_DUPLICATE,
      duplicate,
      statusMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_FAILED,
      failed,
      statusMessage
    );
  }

  @IsTest
  static void shouldReturnRetryWhenStatusIsUnknownOrMissing() {
    RedAccountComplianceAlertSendResult result = acceptedWith('QUEUED');

    Test.startTest();
    String unknown = result.statusFor(KEY);
    String missing = result.statusFor(MISSING_KEY);
    Test.stopTest();

    String retryMessage = 'An unknown status or a key GCP did not answer must be retried.';
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_RETRY,
      unknown,
      retryMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_RETRY,
      missing,
      retryMessage
    );
    Assert.isNull(result.errorCodeFor(MISSING_KEY), retryMessage);
    Assert.isNull(result.messageFor(MISSING_KEY), retryMessage);
  }

  @IsTest
  static void shouldReturnRetryForEveryKeyWhenRequestWasNotAccepted() {
    RedAccountComplianceAlertSendResult result = acceptedWith('SENT');
    result.isAccepted = false;

    Test.startTest();
    String status = result.statusFor(KEY);
    Test.stopTest();

    String rejectedMessage = 'Nothing is delivered when GCP did not accept the request.';
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_RETRY,
      status,
      rejectedMessage
    );
    Assert.areEqual(ERROR_CODE, result.errorCodeFor(KEY), rejectedMessage);
    Assert.areEqual(ERROR_TEXT, result.messageFor(KEY), rejectedMessage);
  }
}
