/**
 * Keeps one open RedAccountComplianceAlert__c row per non-compliant Red Account.
 * Opens a row (UniqueKey__c = RedAccountId:OpenedDate) when a Red Account starts to qualify and closes
 * open rows whose Red Account no longer qualifies (COMPLIANT or NO_LONGER_RED). A row stays open after
 * notification 3 so the time to compliance can be measured.
 */
public inherited sharing class RedAccountComplianceAlertSync {
  public static final String REASON_COMPLIANT = 'COMPLIANT';
  public static final String REASON_NO_LONGER_RED = 'NO_LONGER_RED';
  public static final String REASON_NO_CSM = 'NO_CSM';
  public static final String REASON_NO_MANAGER = 'NO_MANAGER';
  private static final String KEY_SEPARATOR = ':';

  public Integer openedCount { get; private set; }
  public Integer closedCount { get; private set; }
  public Integer waitingForRecipientCount { get; private set; }

  private final RedAccountComplianceAlertConfig config;
  private final Date today;

  public RedAccountComplianceAlertSync(
    RedAccountComplianceAlertConfig config,
    Date today
  ) {
    this.config = config;
    this.today = today;
    openedCount = 0;
    closedCount = 0;
    waitingForRecipientCount = 0;
  }

  public static String uniqueKey(Id redAccountId, Date openedDate) {
    return String.valueOf(redAccountId) +
      KEY_SEPARATOR +
      String.valueOf(openedDate);
  }

  public void run() {
    Map<Id, Red_Account__c> nonCompliant = selectNonCompliantRedAccounts();
    Set<Id> withOpenRow = new Set<Id>();
    List<RedAccountComplianceAlert__c> closedRows = new List<RedAccountComplianceAlert__c>();
    for (
      RedAccountComplianceAlert__c row : (List<RedAccountComplianceAlert__c>) new RedAccountComplianceAlertSelector()
        .selectOpen()
        .executeQuery()
    ) {
      if (
        row.RedAccount__c != null && nonCompliant.containsKey(row.RedAccount__c)
      ) {
        withOpenRow.add(row.RedAccount__c);
        continue;
      }
      closedRows.add(
        new RedAccountComplianceAlert__c(
          Id = row.Id,
          ClosedDate__c = today,
          CloseReason__c = closeReasonFor(row.RedAccount__r)
        )
      );
    }
    Set<Id> candidates = new Set<Id>(nonCompliant.keySet());
    candidates.removeAll(withOpenRow);
    List<RedAccountComplianceAlert__c> newRows = buildNewRows(
      nonCompliant,
      candidates
    );
    update closedRows;
    insert newRows;
    openedCount = newRows.size();
    closedCount = closedRows.size();
  }

  /**
   * Why an open row stops: COMPLIANT when a link field was filled, otherwise NO_LONGER_RED
   * (the status left the % list, the Red Account got an end date, or it was deleted).
   */
  @TestVisible
  private static String closeReasonFor(Red_Account__c redAccount) {
    if (
      redAccount != null &&
      (redAccount.Related_Renewal_Opportunity__c != null ||
      redAccount.Related_Case__c != null)
    ) {
      return REASON_COMPLIANT;
    }
    return REASON_NO_LONGER_RED;
  }

  /**
   * A Red Account whose latest row was closed because nobody could be notified gets no new row
   * until that recipient becomes reachable; otherwise it would open and close a row every day.
   */
  @TestVisible
  private static Boolean isWaitingForRecipient(
    RedAccountComplianceAlert__c latestRow,
    Red_Account__c redAccount
  ) {
    if (latestRow == null) {
      return false;
    }
    User csm = redAccount.EscalatedAccount__r?.CSM__r;
    if (latestRow.CloseReason__c == REASON_NO_CSM) {
      return !RedAccountComplianceAlertRouter.isReachable(csm);
    }
    if (latestRow.CloseReason__c == REASON_NO_MANAGER) {
      return !RedAccountComplianceAlertRouter.isReachable(csm) ||
        !RedAccountComplianceAlertRouter.isReachable(csm.Manager);
    }
    return false;
  }

  private List<RedAccountComplianceAlert__c> buildNewRows(
    Map<Id, Red_Account__c> nonCompliant,
    Set<Id> candidates
  ) {
    List<RedAccountComplianceAlert__c> newRows = new List<RedAccountComplianceAlert__c>();
    if (candidates.isEmpty()) {
      return newRows;
    }
    Map<Id, RedAccountComplianceAlert__c> latestClosedRows = selectLatestClosedRows(
      candidates
    );
    Set<String> keys = new Set<String>();
    for (Id redAccountId : candidates) {
      Red_Account__c redAccount = nonCompliant.get(redAccountId);
      if (
        isWaitingForRecipient(latestClosedRows.get(redAccountId), redAccount)
      ) {
        waitingForRecipientCount++;
        continue;
      }
      newRows.add(newRow(redAccount));
      keys.add(uniqueKey(redAccountId, today));
    }
    return withoutExistingKeys(newRows, keys);
  }

  private Map<Id, Red_Account__c> selectNonCompliantRedAccounts() {
    return new Map<Id, Red_Account__c>(
      (List<Red_Account__c>) new RedAccountComplianceAlertSelector()
        .selectNonCompliantRedAccounts(config.percentStatuses)
        .executeQuery()
    );
  }

  private static Map<Id, RedAccountComplianceAlert__c> selectLatestClosedRows(
    Set<Id> redAccountIds
  ) {
    Map<Id, RedAccountComplianceAlert__c> redAccountToRow = new Map<Id, RedAccountComplianceAlert__c>();
    for (
      RedAccountComplianceAlert__c row : (List<RedAccountComplianceAlert__c>) new RedAccountComplianceAlertSelector()
        .selectClosedByRedAccountIds(redAccountIds)
        .executeQuery()
    ) {
      if (!redAccountToRow.containsKey(row.RedAccount__c)) {
        redAccountToRow.put(row.RedAccount__c, row);
      }
    }
    return redAccountToRow;
  }

  /** A row closed and reopened on the same day would reuse the key; keep the existing row instead. */
  private static List<RedAccountComplianceAlert__c> withoutExistingKeys(
    List<RedAccountComplianceAlert__c> newRows,
    Set<String> keys
  ) {
    if (newRows.isEmpty()) {
      return newRows;
    }
    Set<String> existingKeys = new Set<String>();
    for (
      RedAccountComplianceAlert__c existing : (List<RedAccountComplianceAlert__c>) new RedAccountComplianceAlertSelector()
        .selectByUniqueKeys(keys)
        .executeQuery()
    ) {
      existingKeys.add(existing.UniqueKey__c);
    }
    if (existingKeys.isEmpty()) {
      return newRows;
    }
    List<RedAccountComplianceAlert__c> kept = new List<RedAccountComplianceAlert__c>();
    for (RedAccountComplianceAlert__c row : newRows) {
      if (!existingKeys.contains(row.UniqueKey__c)) {
        kept.add(row);
      }
    }
    return kept;
  }

  private RedAccountComplianceAlert__c newRow(Red_Account__c redAccount) {
    return new RedAccountComplianceAlert__c(
      RedAccount__c = redAccount.Id,
      Account__c = redAccount.EscalatedAccount__c,
      Csm__c = redAccount.EscalatedAccount__r?.CSM__c,
      UniqueKey__c = uniqueKey(redAccount.Id, today),
      OpenedDate__c = today,
      AlertsSent__c = 0
    );
  }
}
