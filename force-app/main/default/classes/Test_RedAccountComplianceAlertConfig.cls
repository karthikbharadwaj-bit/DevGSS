@IsTest
private class Test_RedAccountComplianceAlertConfig {
  private static final String STATUS_LIST = ' Cancel 90% - Confirmed Intent , Downgrade 25% - Low Risk ,,';
  private static final String BUSINESS_HOURS_NAME = ' 24x7 ';

  @IsTest
  static void shouldUseDefaultsWhenSettingsAreBlank() {
    Test.startTest();
    // newSObject(null, true) applies the field defaults (IsDryRun__c = true), like a record saved in Setup.
    RedAccountComplianceAlertConfig config = new RedAccountComplianceAlertConfig(
      (RedAccountComplianceAlertSettings__c) RedAccountComplianceAlertSettings__c.SObjectType.newSObject(
        null,
        true
      )
    );
    Test.stopTest();

    String switchMessage = 'Blank settings must keep the job disabled and in dry run.';
    String defaultMessage = 'A blank setting must fall back to the agreed default.';
    Assert.isFalse(config.isEnabled, switchMessage);
    Assert.isTrue(config.isDryRun, switchMessage);
    Assert.areEqual(8, config.percentStatuses.size(), defaultMessage);
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_PERCENT_STATUSES,
      config.percentStatuses,
      defaultMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_BUSINESS_HOURS_NAME,
      config.businessHoursName,
      defaultMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_INTERVAL_BUSINESS_DAYS,
      config.intervalBusinessDays,
      defaultMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_BATCH_SIZE,
      config.batchSize,
      defaultMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_BATCH_GAP_MINUTES,
      config.batchGapMinutes,
      defaultMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_MAX_SEND_ATTEMPTS,
      config.maxSendAttempts,
      defaultMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_MAX_LISTED_ACCOUNTS,
      config.maxListedAccounts,
      defaultMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertConfig.DEFAULT_FAILURE_ALERT_THRESHOLD,
      config.failureAlertThreshold,
      defaultMessage
    );
  }

  @IsTest
  static void shouldReadOrgDefaultsWhenSettingsAreSaved() {
    new SObjectBuilder(RedAccountComplianceAlertSettings__c.SObjectType)
      .setField(
        RedAccountComplianceAlertSettings__c.SetupOwnerId,
        UserInfo.getOrganizationId()
      )
      .setField(RedAccountComplianceAlertSettings__c.IsEnabled__c, true)
      .setField(RedAccountComplianceAlertSettings__c.IsDryRun__c, false)
      .setField(
        RedAccountComplianceAlertSettings__c.PercentStatuses__c,
        STATUS_LIST
      )
      .setField(
        RedAccountComplianceAlertSettings__c.BusinessHoursName__c,
        BUSINESS_HOURS_NAME
      )
      .setField(RedAccountComplianceAlertSettings__c.IntervalBusinessDays__c, 3)
      .setField(RedAccountComplianceAlertSettings__c.BatchSize__c, 20)
      .setField(RedAccountComplianceAlertSettings__c.BatchGapMinutes__c, 0)
      .setField(RedAccountComplianceAlertSettings__c.MaxSendAttempts__c, 5)
      .setField(RedAccountComplianceAlertSettings__c.MaxAccountsPerCard__c, 25)
      .setField(
        RedAccountComplianceAlertSettings__c.FailureAlertThreshold__c,
        2
      )
      .create();

    Test.startTest();
    RedAccountComplianceAlertConfig config = RedAccountComplianceAlertConfig.load();
    config.validate();
    Test.stopTest();

    String valueMessage = 'Saved settings must be read, trimmed and split.';
    Assert.isTrue(config.isEnabled, valueMessage);
    Assert.isFalse(config.isDryRun, valueMessage);
    Assert.areEqual(
      new Set<String>{
        'Cancel 90% - Confirmed Intent',
        'Downgrade 25% - Low Risk'
      },
      config.percentStatuses,
      valueMessage
    );
    Assert.areEqual(
      BUSINESS_HOURS_NAME.trim(),
      config.businessHoursName,
      valueMessage
    );
    Assert.areEqual(3, config.intervalBusinessDays, valueMessage);
    Assert.areEqual(20, config.batchSize, valueMessage);
    Assert.areEqual(0, config.batchGapMinutes, valueMessage);
    Assert.areEqual(5, config.maxSendAttempts, valueMessage);
    Assert.areEqual(25, config.maxListedAccounts, valueMessage);
    Assert.areEqual(2, config.failureAlertThreshold, valueMessage);
  }

  @IsTest
  static void shouldThrowConfigExceptionWhenBatchSizeExceedsGcpLimit() {
    RedAccountComplianceAlertConfig config = new RedAccountComplianceAlertConfig(
      new RedAccountComplianceAlertSettings__c(
        BatchSize__c = RedAccountComplianceAlertConfig.MAX_NOTIFICATIONS_PER_REQUEST +
          1
      )
    );
    String errorMessage;

    Test.startTest();
    try {
      config.validate();
    } catch (RedAccountComplianceAlertConfig.ConfigException ex) {
      errorMessage = ex.getMessage();
    }
    Test.stopTest();

    String exceptionMessage = 'A batch above the 200-card GCP limit must be rejected and name the setting.';
    Assert.isNotNull(errorMessage, exceptionMessage);
    Assert.isTrue(
      errorMessage.contains(
        String.valueOf(RedAccountComplianceAlertSettings__c.BatchSize__c)
      ),
      exceptionMessage
    );
  }

  @IsTest
  static void shouldThrowConfigExceptionWhenIntervalIsZero() {
    RedAccountComplianceAlertConfig config = new RedAccountComplianceAlertConfig(
      new RedAccountComplianceAlertSettings__c(IntervalBusinessDays__c = 0)
    );
    String errorMessage;

    Test.startTest();
    try {
      config.validate();
    } catch (RedAccountComplianceAlertConfig.ConfigException ex) {
      errorMessage = ex.getMessage();
    }
    Test.stopTest();

    String exceptionMessage = 'An interval of 0 business days would send every notification on one day.';
    Assert.isNotNull(errorMessage, exceptionMessage);
    Assert.isTrue(
      errorMessage.contains(
        String.valueOf(
          RedAccountComplianceAlertSettings__c.IntervalBusinessDays__c
        )
      ),
      exceptionMessage
    );
  }

  @IsTest
  static void shouldThrowConfigExceptionWhenBatchGapIsTooLong() {
    RedAccountComplianceAlertConfig config = new RedAccountComplianceAlertConfig(
      new RedAccountComplianceAlertSettings__c(
        BatchGapMinutes__c = RedAccountComplianceAlertConfig.MAX_BATCH_GAP_MINUTES +
          1
      )
    );
    Boolean isRejected = false;

    Test.startTest();
    try {
      config.validate();
    } catch (RedAccountComplianceAlertConfig.ConfigException ex) {
      isRejected = true;
    }
    Test.stopTest();

    String exceptionMessage = 'A batch gap above 10 minutes, the longest Salesforce queue delay, must be rejected.';
    Assert.isTrue(isRejected, exceptionMessage);
  }

  @IsTest
  static void shouldThrowConfigExceptionWhenSendAttemptsAreOutOfRange() {
    RedAccountComplianceAlertConfig config = new RedAccountComplianceAlertConfig(
      new RedAccountComplianceAlertSettings__c(
        MaxSendAttempts__c = RedAccountComplianceAlertConfig.MAX_SEND_ATTEMPTS +
          1
      )
    );
    String errorMessage;

    Test.startTest();
    try {
      config.validate();
    } catch (RedAccountComplianceAlertConfig.ConfigException ex) {
      errorMessage = ex.getMessage();
    }
    Test.stopTest();

    String exceptionMessage = 'More send attempts than allowed must be rejected and name the setting.';
    Assert.isNotNull(errorMessage, exceptionMessage);
    Assert.isTrue(
      errorMessage.contains(
        String.valueOf(RedAccountComplianceAlertSettings__c.MaxSendAttempts__c)
      ),
      exceptionMessage
    );
  }
}
