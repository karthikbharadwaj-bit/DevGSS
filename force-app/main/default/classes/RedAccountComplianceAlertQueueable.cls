public without sharing class RedAccountComplianceAlertQueueable implements Queueable, Database.AllowsCallouts {
  @TestVisible
  private static final Integer NO_DELAY_MINUTES = 0;
  @TestVisible
  private static IRedAccountComplianceAlertSender senderOverride;
  @TestVisible
  private static RedAccountComplianceAlertQueueable lastEnqueued;

  @TestVisible
  private final String runId;
  @TestVisible
  private final Date runDate;
  @TestVisible
  private final List<RedAccountComplianceCardBuilder.Delivery> pending;
  @TestVisible
  private Integer delayMinutes;

  public RedAccountComplianceAlertQueueable() {
    this(System.UUID.randomUUID().toString(), Date.today(), null);
  }

  private RedAccountComplianceAlertQueueable(
    String runId,
    Date runDate,
    List<RedAccountComplianceCardBuilder.Delivery> pending
  ) {
    this.runId = runId;
    this.runDate = runDate;
    this.pending = pending;
  }

  public static IRedAccountComplianceAlertSender sender() {
    return senderOverride == null
      ? new RedAccountComplianceAlertGCPSender()
      : senderOverride;
  }

  public void execute(QueueableContext context) {
    try {
      RedAccountComplianceAlertConfig config = RedAccountComplianceAlertConfig.load();
      RedAccountComplianceAlertSvc svc = new RedAccountComplianceAlertSvc(
        config,
        sender(),
        runId,
        runDate
      );
      if (pending == null) {
        enqueueNext(svc.prepare(), NO_DELAY_MINUTES);
        return;
      }
      enqueueNext(svc.sendNextBatch(pending), config.batchGapMinutes);
    } catch (Exception ex) {
      PlatformLog.logException(
        RedAccountComplianceAlertSvc.logSource(
          RedAccountComplianceAlertSvc.CODE_RUN_FAILED
        ),
        ex
      );
    }
  }

  private void enqueueNext(
    List<RedAccountComplianceCardBuilder.Delivery> remaining,
    Integer delayMinutes
  ) {
    if (remaining.isEmpty()) {
      return;
    }
    RedAccountComplianceAlertQueueable next = new RedAccountComplianceAlertQueueable(
      runId,
      runDate,
      remaining
    );
    next.delayMinutes = delayMinutes;
    lastEnqueued = next;
    if (!Test.isRunningTest()) {
      System.enqueueJob(next, delayMinutes);
    }
  }
}
