public inherited sharing class RedAccountComplianceAlertSvc {
  public static final String LOG_SOURCE = 'RedAccountComplianceAlert';
  public static final String CODE_PREPARE_SUMMARY = 'PREPARE_SUMMARY';
  public static final String CODE_BATCH_SUMMARY = 'BATCH_SUMMARY';
  public static final String CODE_NO_RECIPIENT = 'NO_RECIPIENT';
  public static final String CODE_RUN_FAILED = 'RUN_FAILED';
  public static final String CODE_GCP_CALLOUT_FAILED = 'GCP_CALLOUT_FAILED';
  public static final String CODE_GCP_FAILURE_THRESHOLD = 'GCP_FAILURE_THRESHOLD';
  public static final String CODE_ROW_UPDATE_FAILED = 'ROW_UPDATE_FAILED';
  public static final String CODE_BUSINESS_HOURS_MISSING = 'BUSINESS_HOURS_MISSING';
  public static final String LAST_SEND_SENT = 'SENT';
  public static final String LAST_SEND_FAILED = 'FAILED';
  private static final String LOG_SOURCE_FORMAT = '{0}:{1}';
  private static final String PREPARE_FORMAT =
    'dryRun={0} opened={1} waitingForRecipient={2} closedStale={3}' +
    ' notDue={4} rowsRouted={5} closedNoRecipient={6} cards={7}';
  private static final String BATCH_FORMAT =
    'cards={0} sent={1} duplicate={2} failed={3} retry={4}' +
    ' retryLater={5} storedFailed={6} rowsSaved={7} remaining={8}';
  private static final String NO_RECIPIENT_FORMAT = '{0} alerts have nobody to notify.';
  private static final String BUSINESS_HOURS_MISSING_FORMAT = 'No active Business Hours named {0}. Nothing was sent.';
  private static final String FAILURE_THRESHOLD_FORMAT = '{0} cards failed in one batch (threshold {1}).';
  private static final String ROW_UPDATE_FAILED_FORMAT = '{0}: {1}';
  private static final String STATUS_WITH_ATTEMPT_FORMAT = '{0} (attempt {1})';
  private static final String PART_SEPARATOR = ' ';
  private static final Integer MAX_SEND_ERROR_LENGTH = 255;

  private final RedAccountComplianceAlertConfig config;
  private final IRedAccountComplianceAlertSender sender;
  private final String runId;
  private final Date runDate;
  private final List<PlatformLog__c> logs = new List<PlatformLog__c>();

  public RedAccountComplianceAlertSvc(
    RedAccountComplianceAlertConfig config,
    IRedAccountComplianceAlertSender sender,
    String runId,
    Date runDate
  ) {
    this.config = config;
    this.sender = sender;
    this.runId = runId;
    this.runDate = runDate;
  }

  public static String logSource(String code) {
    return String.format(
      LOG_SOURCE_FORMAT,
      new List<Object>{ LOG_SOURCE, code }
    );
  }

  /** The active Business Hours with this name, or null (and a BUSINESS_HOURS_MISSING log) when there is none. */
  public static Id businessHoursId(String businessHoursName) {
    List<BusinessHours> matches = (List<BusinessHours>) new BusinessHoursSelector()
      .selectActiveByName(new List<Object>{ businessHoursName })
      .executeQuery();
    if (matches.isEmpty()) {
      PlatformLog.logResult(
        logSource(CODE_BUSINESS_HOURS_MISSING),
        String.format(
          BUSINESS_HOURS_MISSING_FORMAT,
          new List<Object>{ businessHoursName }
        ),
        null,
        null,
        null,
        false
      );
      return null;
    }
    return matches[0].Id;
  }

  public List<RedAccountComplianceCardBuilder.Delivery> prepare() {
    List<RedAccountComplianceCardBuilder.Delivery> noDeliveries = new List<RedAccountComplianceCardBuilder.Delivery>();
    if (!config.isEnabled) {
      return noDeliveries;
    }
    config.validate();
    Id hoursId = businessHoursId(config.businessHoursName);
    if (hoursId == null) {
      return noDeliveries;
    }
    try {
      RedAccountComplianceAlertSync sync = new RedAccountComplianceAlertSync(
        config,
        runDate
      );
      sync.run();
      List<RedAccountComplianceAlert__c> openRows = (List<RedAccountComplianceAlert__c>) new RedAccountComplianceAlertSelector()
        .selectOpen()
        .executeQuery();
      RedAccountComplianceAlertRouter router = new RedAccountComplianceAlertRouter(
        runDate,
        hoursId,
        config.intervalBusinessDays
      );
      router.route(openRows, selectCsms(openRows));
      List<RedAccountComplianceCardBuilder.Delivery> deliveries = new RedAccountComplianceCardBuilder(
          config,
          runDate
        )
        .build(router.routes);
      if (!config.isDryRun) {
        update router.closedRows;
      }
      logPrepare(sync, router, deliveries);
      return config.isDryRun ? noDeliveries : deliveries;
    } finally {
      writeLogs();
    }
  }

  public List<RedAccountComplianceCardBuilder.Delivery> sendNextBatch(
    List<RedAccountComplianceCardBuilder.Delivery> pending
  ) {
    List<RedAccountComplianceCardBuilder.Delivery> remaining = new List<RedAccountComplianceCardBuilder.Delivery>();
    if (!config.isEnabled || pending == null || pending.isEmpty()) {
      return remaining;
    }
    config.validate();
    List<RedAccountComplianceCardBuilder.Delivery> batch = new List<RedAccountComplianceCardBuilder.Delivery>();
    for (RedAccountComplianceCardBuilder.Delivery delivery : pending) {
      if (batch.size() < config.batchSize) {
        batch.add(delivery);
      } else {
        remaining.add(delivery);
      }
    }
    try {
      remaining.addAll(deliver(batch, remaining.size()));
    } finally {
      writeLogs();
    }
    return remaining;
  }

  private List<RedAccountComplianceCardBuilder.Delivery> deliver(
    List<RedAccountComplianceCardBuilder.Delivery> batch,
    Integer remainingCount
  ) {
    RedAccountComplianceAlertSendResult result = sender.send(
      new RedAccountComplianceCardBuilder.NotificationBatch(
        runId,
        notificationsOf(batch)
      )
    );
    Datetime answeredAt = Datetime.now();
    Map<String, Integer> statusToCount = new Map<String, Integer>();
    Map<String, String> keyToStatus = new Map<String, String>();
    List<RedAccountComplianceAlert__c> rows = new List<RedAccountComplianceAlert__c>();
    List<RedAccountComplianceCardBuilder.Delivery> retries = new List<RedAccountComplianceCardBuilder.Delivery>();
    Integer storedFailedCount = 0;
    for (RedAccountComplianceCardBuilder.Delivery delivery : batch) {
      delivery.attempts++;
      String key = delivery.notification.idempotencyKey;
      String status = result.statusFor(key);
      statusToCount.put(status, count(statusToCount, status) + 1);
      String failure = failureText(result, key, status);
      keyToStatus.put(
        key,
        String.format(
          STATUS_WITH_ATTEMPT_FORMAT,
          new List<Object>{
            failure == null ? status : failure,
            delivery.attempts
          }
        )
      );
      if (
        RedAccountComplianceAlertSendResult.ACCEPTED_STATUSES.contains(status)
      ) {
        rows.addAll(advance(delivery, answeredAt));
      } else if (isRetryable(status, delivery)) {
        retries.add(delivery);
      } else {
        storedFailedCount++;
        rows.addAll(markFailed(delivery, failure, answeredAt));
      }
    }
    if (!result.isAccepted) {
      bufferLog(CODE_GCP_CALLOUT_FAILED, result.error, null);
    }
    if (
      storedFailedCount > 0 &&
      storedFailedCount >= config.failureAlertThreshold
    ) {
      bufferLog(
        CODE_GCP_FAILURE_THRESHOLD,
        String.format(
          FAILURE_THRESHOLD_FORMAT,
          new List<Object>{ storedFailedCount, config.failureAlertThreshold }
        ),
        null
      );
    }
    Integer savedCount = saveRows(rows);
    bufferLog(
      CODE_BATCH_SUMMARY,
      String.format(
        BATCH_FORMAT,
        new List<Object>{
          batch.size(),
          count(statusToCount, RedAccountComplianceAlertSendResult.STATUS_SENT),
          count(
            statusToCount,
            RedAccountComplianceAlertSendResult.STATUS_DUPLICATE
          ),
          count(
            statusToCount,
            RedAccountComplianceAlertSendResult.STATUS_FAILED
          ),
          count(
            statusToCount,
            RedAccountComplianceAlertSendResult.STATUS_RETRY
          ),
          retries.size(),
          storedFailedCount,
          savedCount,
          remainingCount + retries.size()
        }
      ),
      JSON.serializePretty(keyToStatus)
    );
    return retries;
  }

  /** A delivered card moves each of its rows to its level and records the step date. Rows stay open. */
  private List<RedAccountComplianceAlert__c> advance(
    RedAccountComplianceCardBuilder.Delivery delivery,
    Datetime answeredAt
  ) {
    List<RedAccountComplianceAlert__c> rows = new List<RedAccountComplianceAlert__c>();
    for (
      RedAccountComplianceCardBuilder.RowAdvance rowAdvance : delivery.rowAdvances
    ) {
      RedAccountComplianceAlert__c row = new RedAccountComplianceAlert__c(
        Id = rowAdvance.rowId,
        Csm__c = rowAdvance.csmId,
        AlertsSent__c = rowAdvance.level,
        LastAlertDate__c = runDate,
        LastSendStatus__c = LAST_SEND_SENT,
        LastSendDate__c = answeredAt,
        LastSendError__c = null
      );
      if (rowAdvance.level == RedAccountComplianceAlertRouter.LEVEL_FIRST) {
        row.Step1SentDate__c = runDate;
      } else if (
        rowAdvance.level == RedAccountComplianceAlertRouter.LEVEL_SECOND
      ) {
        row.Step2SentDate__c = runDate;
      } else {
        row.Step3SentDate__c = runDate;
        row.Step3Recipient__c = rowAdvance.recipientId;
      }
      rows.add(row);
    }
    return rows;
  }

  private Boolean isRetryable(
    String status,
    RedAccountComplianceCardBuilder.Delivery delivery
  ) {
    return status == RedAccountComplianceAlertSendResult.STATUS_RETRY &&
      delivery.attempts < config.maxSendAttempts;
  }

  private static List<RedAccountComplianceAlert__c> markFailed(
    RedAccountComplianceCardBuilder.Delivery delivery,
    String failure,
    Datetime answeredAt
  ) {
    List<RedAccountComplianceAlert__c> rows = new List<RedAccountComplianceAlert__c>();
    for (
      RedAccountComplianceCardBuilder.RowAdvance rowAdvance : delivery.rowAdvances
    ) {
      rows.add(
        new RedAccountComplianceAlert__c(
          Id = rowAdvance.rowId,
          LastSendStatus__c = LAST_SEND_FAILED,
          LastSendDate__c = answeredAt,
          LastSendError__c = failure
        )
      );
    }
    return rows;
  }

  private static String failureText(
    RedAccountComplianceAlertSendResult result,
    String key,
    String status
  ) {
    if (
      RedAccountComplianceAlertSendResult.ACCEPTED_STATUSES.contains(status)
    ) {
      return null;
    }
    if (!result.isAccepted) {
      return result.error?.abbreviate(MAX_SEND_ERROR_LENGTH);
    }
    List<String> parts = new List<String>{ status };
    for (
      String part : new List<String>{
        result.errorCodeFor(key),
        result.messageFor(key)
      }
    ) {
      if (String.isNotBlank(part)) {
        parts.add(part);
      }
    }
    return String.join(parts, PART_SEPARATOR).abbreviate(MAX_SEND_ERROR_LENGTH);
  }

  private Integer saveRows(List<RedAccountComplianceAlert__c> rows) {
    Integer savedCount = 0;
    List<Database.SaveResult> results = Database.update(rows, false);
    for (Integer index = 0; index < results.size(); index++) {
      if (results[index].isSuccess()) {
        savedCount++;
        continue;
      }
      bufferLog(
        CODE_ROW_UPDATE_FAILED,
        String.format(
          ROW_UPDATE_FAILED_FORMAT,
          new List<Object>{
            rows[index].Id,
            results[index].getErrors()[0].getMessage()
          }
        ),
        null
      );
    }
    return savedCount;
  }

  private void logPrepare(
    RedAccountComplianceAlertSync sync,
    RedAccountComplianceAlertRouter router,
    List<RedAccountComplianceCardBuilder.Delivery> deliveries
  ) {
    if (!router.unreachableToRowCount.isEmpty()) {
      bufferLog(
        CODE_NO_RECIPIENT,
        String.format(
          NO_RECIPIENT_FORMAT,
          new List<Object>{ router.closedRows.size() }
        ),
        JSON.serializePretty(router.unreachableToRowCount)
      );
    }
    bufferLog(
      CODE_PREPARE_SUMMARY,
      String.format(
        PREPARE_FORMAT,
        new List<Object>{
          config.isDryRun,
          sync.openedCount,
          sync.waitingForRecipientCount,
          sync.closedCount,
          router.notDueCount,
          router.routes.size(),
          router.closedRows.size(),
          deliveries.size()
        }
      ),
      config.isDryRun ? JSON.serializePretty(notificationsOf(deliveries)) : null
    );
  }

  private static Map<Id, User> selectCsms(
    List<RedAccountComplianceAlert__c> openRows
  ) {
    Set<Id> csmIds = new Set<Id>();
    for (RedAccountComplianceAlert__c row : openRows) {
      csmIds.add(RedAccountComplianceAlertRouter.csmIdOf(row));
    }
    csmIds.remove(null);
    if (csmIds.isEmpty()) {
      return new Map<Id, User>();
    }
    return new Map<Id, User>(
      (List<User>) new RedAccountComplianceAlertSelector()
        .selectUsersWithManagerByIds(csmIds)
        .executeQuery()
    );
  }

  private static List<RedAccountComplianceCardBuilder.Notification> notificationsOf(
    List<RedAccountComplianceCardBuilder.Delivery> deliveries
  ) {
    List<RedAccountComplianceCardBuilder.Notification> notifications = new List<RedAccountComplianceCardBuilder.Notification>();
    for (RedAccountComplianceCardBuilder.Delivery delivery : deliveries) {
      notifications.add(delivery.notification);
    }
    return notifications;
  }

  private static Integer count(
    Map<String, Integer> statusToCount,
    String status
  ) {
    return statusToCount.containsKey(status) ? statusToCount.get(status) : 0;
  }

  private void bufferLog(String code, String message, String details) {
    logs.add(
      PlatformLog.buildLog(logSource(code), message, null, runId, details)
    );
  }

  private void writeLogs() {
    if (logs.isEmpty()) {
      return;
    }
    PlatformLog.logResults(logs);
    logs.clear();
  }
}
