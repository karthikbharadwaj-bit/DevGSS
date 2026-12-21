@IsTest
private class Test_RedAccountComplianceAlertSvc {
  private static final String RUN_ID = 'run-1';
  private static final String NAME_ALPHA = 'Svc Alpha';
  private static final String NAME_BETA = 'Svc Beta';
  private static final String NAME_GAMMA = 'Svc Gamma';
  private static final String NAME_INACTIVE_CSM = 'Svc Inactive CSM';
  private static final String NAME_NO_MANAGER = 'Svc No Manager';
  private static final String CALLOUT_ERROR = 'HTTP 503: Service Unavailable';
  private static final String MISSING_BUSINESS_HOURS = 'Red Account Compliance Missing Hours';
  private static final Date MONDAY = RedAccountComplianceAlertTestData.MONDAY;
  private static final Date TUESDAY = MONDAY.addDays(1);
  private static final Date WEDNESDAY = MONDAY.addDays(2);
  private static final Date FRIDAY = MONDAY.addDays(4);
  private static final Date NEXT_MONDAY = MONDAY.addDays(7);

  @TestSetup
  static void testData() {
    RedAccountComplianceAlertTestData.createUsers();
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    String cancel = RedAccountComplianceAlertTestData.STATUS_CANCEL_75;
    RedAccountComplianceAlertTestData.createRedAccounts(
      users.get(RedAccountComplianceAlertTestData.CSM).Id,
      new List<String>{ NAME_ALPHA, NAME_BETA },
      cancel
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      users.get(RedAccountComplianceAlertTestData.OTHER_CSM).Id,
      new List<String>{ NAME_GAMMA },
      cancel
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      users.get(RedAccountComplianceAlertTestData.INACTIVE_CSM).Id,
      new List<String>{ NAME_INACTIVE_CSM },
      cancel
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      users.get(RedAccountComplianceAlertTestData.CSM_OF_INACTIVE_MANAGER).Id,
      new List<String>{ NAME_NO_MANAGER },
      cancel
    );
    RedAccountComplianceAlertTestData.createSettings(true, false);
  }

  private static RedAccountComplianceAlertSvc svc(
    RedAccountComplianceAlertTestData.FakeSender sender,
    Date runDate
  ) {
    return new RedAccountComplianceAlertSvc(
      RedAccountComplianceAlertConfig.load(),
      sender,
      RUN_ID,
      runDate
    );
  }

  private static void runDay(
    RedAccountComplianceAlertTestData.FakeSender sender,
    Date runDate
  ) {
    RedAccountComplianceAlertSvc daySvc = svc(sender, runDate);
    daySvc.sendNextBatch(daySvc.prepare());
  }

  @IsTest
  static void shouldSendFirstNotificationToCsmsAndAdvanceRows() {
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    RedAccountComplianceAlertSvc alertSvc = svc(sender, MONDAY);

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = alertSvc.prepare();
    List<RedAccountComplianceCardBuilder.Delivery> remaining = alertSvc.sendNextBatch(
      deliveries
    );
    Test.stopTest();

    String deliveryMessage = 'One card per reachable CSM must be sent in one batch.';
    String advanceMessage = 'Accepted cards must move rows to notification 1 and record the date; rows stay open.';
    String closeMessage = 'An inactive CSM must close the row as NO_CSM and be logged.';
    Assert.areEqual(3, deliveries.size(), deliveryMessage);
    Assert.isTrue(remaining.isEmpty(), deliveryMessage);
    Assert.areEqual(1, sender.batches.size(), deliveryMessage);
    Assert.areEqual(RUN_ID, sender.batches[0].runId, deliveryMessage);
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.areEqual(1, rows.get(NAME_ALPHA).AlertsSent__c, advanceMessage);
    Assert.areEqual(
      MONDAY,
      rows.get(NAME_ALPHA).Step1SentDate__c,
      advanceMessage
    );
    Assert.areEqual(
      MONDAY,
      rows.get(NAME_BETA).LastAlertDate__c,
      advanceMessage
    );
    Assert.isNull(rows.get(NAME_ALPHA).ClosedDate__c, advanceMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSvc.LAST_SEND_SENT,
      rows.get(NAME_ALPHA).LastSendStatus__c,
      advanceMessage
    );
    Assert.isNotNull(rows.get(NAME_ALPHA).LastSendDate__c, advanceMessage);
    Assert.isNull(rows.get(NAME_ALPHA).LastSendError__c, advanceMessage);
    Assert.areEqual(1, rows.get(NAME_NO_MANAGER).AlertsSent__c, advanceMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_CSM,
      rows.get(NAME_INACTIVE_CSM).CloseReason__c,
      closeMessage
    );
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_NO_RECIPIENT
      ),
      closeMessage
    );
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_PREPARE_SUMMARY
      ),
      deliveryMessage
    );
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_BATCH_SUMMARY
      ),
      deliveryMessage
    );
  }

  @IsTest
  static void shouldEscalateToManagerAndKeepRowOpenWhenStillNonCompliant() {
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    runDay(sender, MONDAY);
    runDay(sender, TUESDAY);
    runDay(sender, WEDNESDAY);

    Test.startTest();
    runDay(sender, FRIDAY);
    runDay(sender, NEXT_MONDAY);
    Test.stopTest();

    String progressionMessage = 'Notifications 1 and 2 go to the CSM two working days apart, 3 to the manager, and the row stays open.';
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    RedAccountComplianceAlert__c alpha = rows.get(NAME_ALPHA);
    Assert.areEqual(3, sender.batches.size(), progressionMessage);
    Assert.areEqual(3, alpha.AlertsSent__c, progressionMessage);
    Assert.areEqual(MONDAY, alpha.Step1SentDate__c, progressionMessage);
    Assert.areEqual(WEDNESDAY, alpha.Step2SentDate__c, progressionMessage);
    Assert.areEqual(FRIDAY, alpha.Step3SentDate__c, progressionMessage);
    Assert.areEqual(
      users.get(RedAccountComplianceAlertTestData.MANAGER).Id,
      alpha.Step3Recipient__c,
      progressionMessage
    );
    Assert.isNull(alpha.ClosedDate__c, progressionMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_MANAGER,
      rows.get(NAME_NO_MANAGER).CloseReason__c,
      progressionMessage
    );
    Assert.areEqual(
      2,
      rows.get(NAME_NO_MANAGER).AlertsSent__c,
      progressionMessage
    );
    RedAccountComplianceCardBuilder.Notification managerCard = sender.batches[2]
      .notifications[0];
    Assert.areEqual(
      1,
      sender.batches[2].notifications.size(),
      progressionMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_MANAGER,
      managerCard.escalationLevel,
      progressionMessage
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.RECIPIENT_TYPE_MANAGER,
      managerCard.recipientType,
      progressionMessage
    );
    Assert.areEqual(
      users.get(RedAccountComplianceAlertTestData.MANAGER).Id,
      managerCard.recipient.sfUserId,
      progressionMessage
    );
    Assert.areEqual(2, managerCard.card.sections.size(), progressionMessage);
    Assert.isNotNull(managerCard.card.sections[0].note, progressionMessage);
  }

  @IsTest
  static void shouldCloseRowWhenRedAccountIsResolved() {
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    runDay(sender, MONDAY);
    Red_Account__c alpha = [
      SELECT Id
      FROM Red_Account__c
      WHERE EscalatedAccount__r.Name = :NAME_ALPHA
    ];
    alpha.Status__c = RedAccountComplianceAlertTestData.STATUS_RESOLVED_SAVED;
    RedAccountComplianceAlertTestData.updateRedAccountsWithoutTriggers(
      new List<Red_Account__c>{ alpha }
    );

    Test.startTest();
    runDay(sender, WEDNESDAY);
    Test.stopTest();

    String resolvedMessage = 'A resolved Red Account must close its row and get no further notification.';
    RedAccountComplianceAlert__c row = RedAccountComplianceAlertTestData.rowsByAccountName()
      .get(NAME_ALPHA);
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_LONGER_RED,
      row.CloseReason__c,
      resolvedMessage
    );
    Assert.areEqual(WEDNESDAY, row.ClosedDate__c, resolvedMessage);
    Assert.areEqual(1, row.AlertsSent__c, resolvedMessage);
  }

  @IsTest
  static void shouldStoreFailedAndLogThresholdWhenGcpReportsFailed() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.FailureAlertThreshold__c,
      1
    );
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    sender.status = RedAccountComplianceAlertSendResult.STATUS_FAILED;
    RedAccountComplianceAlertSvc alertSvc = svc(sender, MONDAY);
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = alertSvc.prepare();

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> remaining = alertSvc.sendNextBatch(
      deliveries
    );
    Test.stopTest();

    String failedMessage = 'FAILED cards must not advance or be retried in the run; their rows must store the failure.';
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.isTrue(remaining.isEmpty(), failedMessage);
    Assert.areEqual(0, rows.get(NAME_ALPHA).AlertsSent__c, failedMessage);
    Assert.isNull(rows.get(NAME_ALPHA).Step1SentDate__c, failedMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSvc.LAST_SEND_FAILED,
      rows.get(NAME_ALPHA).LastSendStatus__c,
      failedMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSendResult.STATUS_FAILED,
      rows.get(NAME_ALPHA).LastSendError__c,
      failedMessage
    );
    Assert.isNotNull(rows.get(NAME_ALPHA).LastSendDate__c, failedMessage);
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_GCP_FAILURE_THRESHOLD
      ),
      failedMessage
    );
  }

  @IsTest
  static void shouldReturnCardsForRetryWhenGcpRejectsRequest() {
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    sender.isAccepted = false;
    sender.status = CALLOUT_ERROR;
    RedAccountComplianceAlertSvc alertSvc = svc(sender, MONDAY);
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = alertSvc.prepare();

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> remaining = alertSvc.sendNextBatch(
      deliveries
    );
    Test.stopTest();

    String retryMessage = 'A rejected request must hand every card back for another attempt and log the callout failure.';
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.areEqual(deliveries.size(), remaining.size(), retryMessage);
    Assert.areEqual(1, remaining[0].attempts, retryMessage);
    Assert.areEqual(0, rows.get(NAME_ALPHA).AlertsSent__c, retryMessage);
    Assert.isNull(rows.get(NAME_ALPHA).LastSendStatus__c, retryMessage);
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_GCP_CALLOUT_FAILED
      ),
      retryMessage
    );
  }

  @IsTest
  static void shouldAdvanceRowsWhenRetrySucceedsWithSameKey() {
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    sender.status = RedAccountComplianceAlertSendResult.STATUS_RETRY;
    RedAccountComplianceAlertSvc alertSvc = svc(sender, MONDAY);
    List<RedAccountComplianceCardBuilder.Delivery> retries = alertSvc.sendNextBatch(
      alertSvc.prepare()
    );
    sender.status = RedAccountComplianceAlertSendResult.STATUS_DUPLICATE;

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> remaining = alertSvc.sendNextBatch(
      retries
    );
    Test.stopTest();

    String retryMessage = 'A card answered RETRY must be sent again in the run with the same key and advance once delivered.';
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.isTrue(remaining.isEmpty(), retryMessage);
    Assert.areEqual(
      sender.batches[0].notifications[0].idempotencyKey,
      sender.batches[1].notifications[0].idempotencyKey,
      retryMessage
    );
    Assert.areEqual(1, rows.get(NAME_ALPHA).AlertsSent__c, retryMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSvc.LAST_SEND_SENT,
      rows.get(NAME_ALPHA).LastSendStatus__c,
      retryMessage
    );
  }

  @IsTest
  static void shouldStoreFailedWhenSendAttemptsAreUsedUp() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.MaxSendAttempts__c,
      1
    );
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    sender.isAccepted = false;
    sender.status = CALLOUT_ERROR;
    RedAccountComplianceAlertSvc alertSvc = svc(sender, MONDAY);
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = alertSvc.prepare();

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> remaining = alertSvc.sendNextBatch(
      deliveries
    );
    Test.stopTest();

    String exhaustedMessage = 'A card still not taken after the last attempt must be stored as FAILED with the error.';
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.isTrue(remaining.isEmpty(), exhaustedMessage);
    Assert.areEqual(0, rows.get(NAME_ALPHA).AlertsSent__c, exhaustedMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSvc.LAST_SEND_FAILED,
      rows.get(NAME_ALPHA).LastSendStatus__c,
      exhaustedMessage
    );
    Assert.areEqual(
      CALLOUT_ERROR,
      rows.get(NAME_ALPHA).LastSendError__c,
      exhaustedMessage
    );
  }

  @IsTest
  static void shouldSendFirstBatchOnlyWhenDeliveriesExceedBatchSize() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.BatchSize__c,
      2
    );
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    RedAccountComplianceAlertSvc alertSvc = svc(sender, MONDAY);
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = alertSvc.prepare();

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> remaining = alertSvc.sendNextBatch(
      deliveries
    );
    Test.stopTest();

    String batchMessage = 'Only batchSize cards may go in one GCP request; the rest wait for the next job.';
    Assert.areEqual(2, sender.batches[0].notifications.size(), batchMessage);
    Assert.areEqual(1, remaining.size(), batchMessage);
    Assert.areEqual(
      deliveries[2].notification.idempotencyKey,
      remaining[0].notification.idempotencyKey,
      batchMessage
    );
  }

  @IsTest
  static void shouldOnlyWriteRowsWhenDryRun() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.IsDryRun__c,
      true
    );
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = svc(
        sender,
        MONDAY
      )
      .prepare();
    Test.stopTest();

    String dryRunMessage = 'A dry run must open rows and log the cards but send nothing and close nothing for routing.';
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.isTrue(deliveries.isEmpty(), dryRunMessage);
    Assert.isTrue(sender.batches.isEmpty(), dryRunMessage);
    Assert.areEqual(5, rows.size(), dryRunMessage);
    Assert.isNull(rows.get(NAME_INACTIVE_CSM).ClosedDate__c, dryRunMessage);
    String summarySource = RedAccountComplianceAlertSvc.logSource(
      RedAccountComplianceAlertSvc.CODE_PREPARE_SUMMARY
    );
    PlatformLog__c summary = [
      SELECT OutboundMessage__c
      FROM PlatformLog__c
      WHERE Source__c = :summarySource
    ];
    Assert.isTrue(
      summary.OutboundMessage__c.contains(NAME_ALPHA),
      dryRunMessage
    );
    Assert.isTrue(
      summary.OutboundMessage__c.contains('RED_ACCOUNT_COMPLIANCE'),
      dryRunMessage
    );
  }

  @IsTest
  static void shouldStopAndLogWhenBusinessHoursAreMissing() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.BusinessHoursName__c,
      MISSING_BUSINESS_HOURS
    );
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = svc(
        sender,
        MONDAY
      )
      .prepare();
    Test.stopTest();

    String missingMessage = 'Unknown Business Hours must stop the run before any row is written, with a log.';
    Assert.isTrue(deliveries.isEmpty(), missingMessage);
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM RedAccountComplianceAlert__c],
      missingMessage
    );
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_BUSINESS_HOURS_MISSING
      ),
      missingMessage
    );
  }

  @IsTest
  static void shouldDoNothingWhenDisabled() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.IsEnabled__c,
      false
    );
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    RedAccountComplianceAlertSvc alertSvc = svc(sender, MONDAY);

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = alertSvc.prepare();
    Test.stopTest();

    String disabledMessage = 'A disabled job must not create rows.';
    Assert.isTrue(deliveries.isEmpty(), disabledMessage);
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM RedAccountComplianceAlert__c],
      disabledMessage
    );
  }
}
