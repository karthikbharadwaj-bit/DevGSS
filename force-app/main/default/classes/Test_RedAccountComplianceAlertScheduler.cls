@IsTest
private class Test_RedAccountComplianceAlertScheduler {
  private static final String MISSING_BUSINESS_HOURS = 'Red Account Compliance Missing Hours';
  private static final String CRON_EXPRESSION = '0 0 7 ? * MON-FRI';
  private static final Integer RUN_HOUR = 7;
  private static final Integer NOON = 12;
  private static final Integer MAX_DAYS_SCANNED = 30;

  @TestSetup
  static void testData() {
    RedAccountComplianceAlertTestData.createSettings(true, false);
  }

  /** Noon on the next weekday that is not a holiday in the default Business Hours. */
  private static Datetime nextWorkingMoment() {
    Id businessHoursId = ((List<BusinessHours>) new BusinessHoursSelector()
        .selectActiveByName(
          new List<Object>{
            RedAccountComplianceAlertConfig.DEFAULT_BUSINESS_HOURS_NAME
          }
        )
        .executeQuery())[0]
      .Id;
    Date day = Date.today();
    RedAccountComplianceAlertRouter calendar = new RedAccountComplianceAlertRouter(
      day,
      businessHoursId,
      1
    );
    for (
      Integer scanned = 0;
      scanned < MAX_DAYS_SCANNED && !calendar.isWorkingDay(day);
      scanned++
    ) {
      day = day.addDays(1);
    }
    return Datetime.newInstance(day, Time.newInstance(NOON, 0, 0, 0));
  }

  private static Datetime nextSaturday() {
    Date day = Date.today();
    RedAccountComplianceAlertRouter weekdays = new RedAccountComplianceAlertRouter(
      day,
      null,
      1
    );
    while (
      weekdays.isWorkingDay(day) || weekdays.isWorkingDay(day.addDays(1))
    ) {
      day = day.addDays(1);
    }
    return Datetime.newInstance(day, Time.newInstance(NOON, 0, 0, 0));
  }

  @IsTest
  static void shouldEnqueueRunWhenEnabledOnWorkingDay() {
    RedAccountComplianceAlertQueueable.senderOverride = new RedAccountComplianceAlertTestData.FakeSender();
    Datetime workingMoment = nextWorkingMoment();

    Test.startTest();
    Boolean isEnqueued = RedAccountComplianceAlertScheduler.enqueueRun(
      workingMoment
    );
    Integer queuedJobs = Limits.getQueueableJobs();
    Test.stopTest();

    String enqueueMessage = 'An enabled job must start one run on a working day.';
    Assert.isTrue(isEnqueued, enqueueMessage);
    Assert.areEqual(1, queuedJobs, enqueueMessage);
  }

  @IsTest
  static void shouldSkipRunWhenDisabled() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.IsEnabled__c,
      false
    );

    Test.startTest();
    new RedAccountComplianceAlertScheduler().execute(null);
    Integer queuedJobs = Limits.getQueueableJobs();
    Test.stopTest();

    Assert.areEqual(0, queuedJobs, 'A disabled job must not start a run.');
  }

  @IsTest
  static void shouldSkipRunOnWeekend() {
    Test.startTest();
    Boolean isEnqueued = RedAccountComplianceAlertScheduler.enqueueRun(
      nextSaturday()
    );
    Test.stopTest();

    Assert.isFalse(
      isEnqueued,
      'No run may start on a weekend, even when the Business Hours are 24x7.'
    );
  }

  @IsTest
  static void shouldSkipRunAndLogWhenBusinessHoursAreMissing() {
    RedAccountComplianceAlertTestData.updateSettings(
      RedAccountComplianceAlertSettings__c.BusinessHoursName__c,
      MISSING_BUSINESS_HOURS
    );

    Test.startTest();
    Boolean isEnqueued = RedAccountComplianceAlertScheduler.enqueueRun(
      Datetime.now()
    );
    Test.stopTest();

    String missingMessage = 'Unknown Business Hours must skip the run and write a log.';
    Assert.isFalse(isEnqueued, missingMessage);
    Assert.areEqual(
      1,
      RedAccountComplianceAlertTestData.logCount(
        RedAccountComplianceAlertSvc.CODE_BUSINESS_HOURS_MISSING
      ),
      missingMessage
    );
  }

  @IsTest
  static void shouldScheduleWeekdayJobWhenScheduledDaily() {
    Test.startTest();
    Id jobId = RedAccountComplianceAlertScheduler.scheduleDaily(RUN_HOUR);
    Test.stopTest();

    CronTrigger scheduledJob = [
      SELECT CronExpression
      FROM CronTrigger
      WHERE Id = :jobId
    ];
    Assert.areEqual(
      CRON_EXPRESSION,
      scheduledJob.CronExpression,
      'The job must run once a day, Monday to Friday, at the given hour.'
    );
  }
}
