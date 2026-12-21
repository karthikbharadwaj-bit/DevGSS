public with sharing class RedAccountComplianceAlertScheduler implements Schedulable {
  public static final String JOB_NAME = 'Red Account Compliance Alert';
  private static final String CRON_FORMAT = '0 0 {0} ? * MON-FRI';
  private static final Integer ANY_INTERVAL = 1;

  public void execute(SchedulableContext context) {
    enqueueRun(Datetime.now());
  }

  public static Id scheduleDaily(Integer hour) {
    return System.schedule(
      JOB_NAME,
      String.format(CRON_FORMAT, new List<Object>{ String.valueOf(hour) }),
      new RedAccountComplianceAlertScheduler()
    );
  }

  @TestVisible
  private static Boolean enqueueRun(Datetime moment) {
    RedAccountComplianceAlertConfig config = RedAccountComplianceAlertConfig.load();
    if (
      !config.isEnabled ||
      !isWorkingDay(config.businessHoursName, moment) ||
      hasActiveRun()
    ) {
      return false;
    }
    System.enqueueJob(new RedAccountComplianceAlertQueueable());
    return true;
  }

  /** Monday to Friday and not a holiday in the Business Hours; false (and a log) when they are missing. */
  @TestVisible
  private static Boolean isWorkingDay(
    String businessHoursName,
    Datetime moment
  ) {
    Id businessHoursId = RedAccountComplianceAlertSvc.businessHoursId(
      businessHoursName
    );
    if (businessHoursId == null) {
      return false;
    }
    Date day = moment.date();
    return new RedAccountComplianceAlertRouter(
        day,
        businessHoursId,
        ANY_INTERVAL
      )
      .isWorkingDay(day);
  }

  private static Boolean hasActiveRun() {
    return !new RedAccountComplianceAlertSelector()
      .selectActiveQueueableJobsByClassName(
        RedAccountComplianceAlertQueueable.class.getName()
      )
      .executeQuery()
      .isEmpty();
  }
}
