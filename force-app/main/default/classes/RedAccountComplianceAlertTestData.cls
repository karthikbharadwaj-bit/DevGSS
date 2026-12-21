@IsTest
public class RedAccountComplianceAlertTestData {
  public static final String MANAGER = 'RacaTestManager';
  public static final String CSM = 'RacaTestCsm';
  public static final String OTHER_CSM = 'RacaTestOtherCsm';
  public static final String INACTIVE_CSM = 'RacaTestInactiveCsm';
  public static final String INACTIVE_MANAGER = 'RacaTestInactiveManager';
  public static final String CSM_OF_INACTIVE_MANAGER = 'RacaTestCsmOfInactiveManager';
  public static final String CSM_WITHOUT_MANAGER = 'RacaTestCsmWithoutManager';
  public static final String STATUS_CANCEL_75 = 'Cancel 75% - High Risk';
  public static final String STATUS_DOWNGRADE_50 = 'Downgrade 50% - Medium Risk';
  public static final String STATUS_WATCH_LIST = 'Red - Watch List';
  public static final String STATUS_RESOLVED_SAVED = 'Resolved - Saved';
  public static final String ACCOUNT_BEFORE_HANDLER = 'AccountTriggerHandler.AccountBefore';
  public static final String ACCOUNT_AFTER_HANDLER = 'AccountTriggerHandler.AccountAfter';
  public static final String RED_ACCOUNT_BEFORE_HANDLER = 'RedAccountTriggerHandler.RedAccountBefore';
  /** A Monday in a week without US holidays, so notifications 1, 2 and 3 fall on Monday, Wednesday and Friday. */
  public static final Date MONDAY = Date.newInstance(2026, 12, 7);
  private static final List<String> USER_NAMES = new List<String>{
    MANAGER,
    CSM,
    OTHER_CSM,
    INACTIVE_CSM,
    INACTIVE_MANAGER,
    CSM_OF_INACTIVE_MANAGER,
    CSM_WITHOUT_MANAGER
  };

  public static void createUsers() {
    System.runAs(new User(Id = UserInfo.getUserId())) {
      Id managerId = createUser(MANAGER, true, null);
      createUser(CSM, true, managerId);
      createUser(OTHER_CSM, true, managerId);
      createUser(INACTIVE_CSM, false, managerId);
      Id inactiveManagerId = createUser(INACTIVE_MANAGER, false, null);
      createUser(CSM_OF_INACTIVE_MANAGER, true, inactiveManagerId);
      createUser(CSM_WITHOUT_MANAGER, true, null);
    }
  }

  public static Map<String, User> loadUsers() {
    Set<Id> userIds = new Map<Id, User>(
        [SELECT Id FROM User WHERE LastName IN :USER_NAMES]
      )
      .keySet();
    Map<String, User> nameToUser = new Map<String, User>();
    for (
      User loaded : (List<User>) new RedAccountComplianceAlertSelector()
        .selectUsersWithManagerByIds(userIds)
        .executeQuery()
    ) {
      nameToUser.put(loaded.Name, loaded);
    }
    return nameToUser;
  }

  public static Account buildAccount(Id csmId, String name) {
    return (Account) new SObjectBuilder(Account.SObjectType)
      .setField(Account.Name, name)
      .setField(Account.CSM__c, csmId)
      .build()
      .getRecord();
  }

  public static void insertAccountsWithoutTriggers(List<Account> accounts) {
    Triggers.except(ACCOUNT_BEFORE_HANDLER);
    Triggers.except(ACCOUNT_AFTER_HANDLER);
    insert accounts;
  }

  /** A Red Account that passes the org's validation rules, with both link fields blank. */
  public static Red_Account__c buildRedAccount(Id accountId, String status) {
    return new Red_Account__c(
      EscalatedAccount__c = accountId,
      Issue_Category__c = 'Other',
      Issue_Status__c = 'New',
      Risk_Type__c = 'Elasticity',
      Status__c = status,
      Primary_Competitor__c = 'Comcast',
      Primary_Reason_for_Red__c = 'Support Issues',
      Sub_Reason_for_Red__c = '3rd Party Integrations',
      Executive_Summary__c = 'Red Account Compliance Alert test.',
      Best_Case_Downsell__c = 1000,
      Likely_Case_Downsell__c = 500
    );
  }

  public static void insertRedAccountsWithoutTriggers(
    List<Red_Account__c> redAccounts
  ) {
    Triggers.except(RED_ACCOUNT_BEFORE_HANDLER);
    insert redAccounts;
  }

  public static void updateRedAccountsWithoutTriggers(
    List<Red_Account__c> redAccounts
  ) {
    Triggers.except(RED_ACCOUNT_BEFORE_HANDLER);
    update redAccounts;
  }

  /** One Account per name, each with one non-compliant Red Account, all with the given CSM. */
  public static Map<String, Red_Account__c> createRedAccounts(
    Id csmId,
    List<String> accountNames,
    String status
  ) {
    List<Account> accounts = new List<Account>();
    for (String accountName : accountNames) {
      accounts.add(buildAccount(csmId, accountName));
    }
    insertAccountsWithoutTriggers(accounts);
    List<Red_Account__c> redAccounts = new List<Red_Account__c>();
    for (Account parent : accounts) {
      redAccounts.add(buildRedAccount(parent.Id, status));
    }
    insertRedAccountsWithoutTriggers(redAccounts);
    Map<String, Red_Account__c> nameToRedAccount = new Map<String, Red_Account__c>();
    for (Integer index = 0; index < accounts.size(); index++) {
      nameToRedAccount.put(accounts[index].Name, redAccounts[index]);
    }
    return nameToRedAccount;
  }

  public static void createSettings(Boolean isEnabled, Boolean isDryRun) {
    new SObjectBuilder(RedAccountComplianceAlertSettings__c.SObjectType)
      .setField(
        RedAccountComplianceAlertSettings__c.SetupOwnerId,
        UserInfo.getOrganizationId()
      )
      .setField(RedAccountComplianceAlertSettings__c.IsEnabled__c, isEnabled)
      .setField(RedAccountComplianceAlertSettings__c.IsDryRun__c, isDryRun)
      .create();
  }

  public static void updateSettings(Schema.SObjectField field, Object value) {
    RedAccountComplianceAlertSettings__c settings = RedAccountComplianceAlertSettings__c.getOrgDefaults();
    settings.put(field, value);
    update settings;
  }

  public static Map<String, RedAccountComplianceAlert__c> rowsByAccountName() {
    Map<String, RedAccountComplianceAlert__c> nameToRow = new Map<String, RedAccountComplianceAlert__c>();
    for (RedAccountComplianceAlert__c row : [
      SELECT
        Id,
        Account__r.Name,
        RedAccount__c,
        Csm__c,
        UniqueKey__c,
        OpenedDate__c,
        AlertsSent__c,
        LastAlertDate__c,
        Step1SentDate__c,
        Step2SentDate__c,
        Step3SentDate__c,
        Step3Recipient__c,
        ClosedDate__c,
        CloseReason__c,
        LastSendStatus__c,
        LastSendDate__c,
        LastSendError__c
      FROM RedAccountComplianceAlert__c
      ORDER BY CreatedDate ASC
    ]) {
      nameToRow.put(row.Account__r.Name, row);
    }
    return nameToRow;
  }

  public static Integer logCount(String code) {
    String source = RedAccountComplianceAlertSvc.logSource(code);
    return [SELECT COUNT() FROM PlatformLog__c WHERE Source__c = :source];
  }

  private static Id createUser(
    String lastName,
    Boolean isActive,
    Id managerId
  ) {
    return new SObjectBuilder(User.SObjectType)
      .setField(User.LastName, lastName)
      .setField(User.IsActive, isActive)
      .setField(User.ManagerId, managerId)
      .create()
      .getRecord()
      .Id;
  }

  public class FakeSender implements IRedAccountComplianceAlertSender {
    public String status = RedAccountComplianceAlertSendResult.STATUS_SENT;
    public Boolean isAccepted = true;
    public List<RedAccountComplianceCardBuilder.NotificationBatch> batches = new List<RedAccountComplianceCardBuilder.NotificationBatch>();

    public RedAccountComplianceAlertSendResult send(
      RedAccountComplianceCardBuilder.NotificationBatch batch
    ) {
      batches.add(batch);
      RedAccountComplianceAlertSendResult result = new RedAccountComplianceAlertSendResult();
      result.isAccepted = isAccepted;
      result.error = isAccepted ? null : status;
      for (
        RedAccountComplianceCardBuilder.Notification notification : batch.notifications
      ) {
        RedAccountComplianceAlertSendResult.ItemResult item = new RedAccountComplianceAlertSendResult.ItemResult();
        item.idempotencyKey = notification.idempotencyKey;
        item.status = status;
        result.keyToResult.put(item.idempotencyKey, item);
      }
      return result;
    }
  }
}
