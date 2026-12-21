@IsTest
private class Test_RedAccountComplianceAlertQueueable {
  private static final String NAME_CSM_CARD = 'Queueable Csm Card';
  private static final String NAME_OTHER_CSM_CARD = 'Queueable Other Csm Card';
  private static final Integer INVALID_BATCH_SIZE = 500;

  @TestSetup
  static void testData() {
    RedAccountComplianceAlertTestData.createUsers();
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    RedAccountComplianceAlertTestData.createRedAccounts(
      users.get(RedAccountComplianceAlertTestData.CSM).Id,
      new List<String>{ NAME_CSM_CARD },
      RedAccountComplianceAlertTestData.STATUS_CANCEL_75
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      users.get(RedAccountComplianceAlertTestData.OTHER_CSM).Id,
      new List<String>{ NAME_OTHER_CSM_CARD },
      RedAccountComplianceAlertTestData.STATUS_DOWNGRADE_50
    );
    RedAccountComplianceAlertTestData.createSettings(true, false);
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.BatchSize__c,
      1
    );
  }

  @IsTest
  static void shouldChainFirstSendJobWithoutDelayWhenRunIsPrepared() {
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    RedAccountComplianceAlertQueueable.senderOverride = sender;

    Test.startTest();
    new RedAccountComplianceAlertQueueable().execute(null);
    Test.stopTest();

    String chainMessage = 'The prepare job must send nothing and chain the first send job straight away.';
    RedAccountComplianceAlertQueueable next = RedAccountComplianceAlertQueueable.lastEnqueued;
    Assert.isTrue(sender.batches.isEmpty(), chainMessage);
    Assert.isNotNull(next, chainMessage);
    Assert.areEqual(2, next.pending.size(), chainMessage);
    Assert.areEqual(
      RedAccountComplianceAlertQueueable.NO_DELAY_MINUTES,
      next.delayMinutes,
      chainMessage
    );
    Assert.areEqual(Date.today(), next.runDate, chainMessage);
  }

  @IsTest
  static void shouldChainNextBatchWithGapWhenCardsRemain() {
    RedAccountComplianceAlertTestData.FakeSender sender = new RedAccountComplianceAlertTestData.FakeSender();
    RedAccountComplianceAlertQueueable.senderOverride = sender;
    RedAccountComplianceAlertQueueable first = new RedAccountComplianceAlertQueueable();
    first.execute(null);
    RedAccountComplianceAlertQueueable sendJob = RedAccountComplianceAlertQueueable.lastEnqueued;

    Test.startTest();
    sendJob.execute(null);
    Test.stopTest();

    String gapMessage = 'A send job must post one batch and chain the rest after the configured gap.';
    RedAccountComplianceAlertQueueable next = RedAccountComplianceAlertQueueable.lastEnqueued;
    Assert.areEqual(1, sender.batches.size(), gapMessage);
    Assert.areEqual(1, next.pending.size(), gapMessage);
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_BATCH_GAP_MINUTES,
      next.delayMinutes,
      gapMessage
    );
    Assert.areEqual(first.runId, next.runId, gapMessage);
  }

  @IsTest
  static void shouldLogRunFailedWhenSettingsAreInvalid() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.BatchSize__c,
      INVALID_BATCH_SIZE
    );
    RedAccountComplianceAlertQueueable.senderOverride = new RedAccountComplianceAlertTestData.FakeSender();

    Test.startTest();
    new RedAccountComplianceAlertQueueable().execute(null);
    Test.stopTest();

    String failedMessage = 'Invalid settings must stop the run and write a RUN_FAILED log.';
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_RUN_FAILED
      ),
      failedMessage
    );
    Assert.isNull(
      RedAccountComplianceAlertQueueable.lastEnqueued,
      failedMessage
    );
    Assert.areEqual(
      0,
      [SELECT COUNT() FROM RedAccountComplianceAlert__c],
      failedMessage
    );
  }

  @IsTest
  static void shouldUseGcpSenderWhenNoOverrideIsSet() {
    Test.startTest();
    IRedAccountComplianceAlertSender sender = RedAccountComplianceAlertQueueable.sender();
    Test.stopTest();

    Assert.isTrue(
      sender instanceof RedAccountComplianceAlertGCPSender,
      'Production runs must post to GCP.'
    );
  }
}
