@IsTest
private class Test_RedAccountComplianceAlertSync {
  private static final String NAME_CANCEL = 'Sync Cancel';
  private static final String NAME_DOWNGRADE = 'Sync Downgrade';
  private static final String NAME_WATCH_LIST = 'Sync Watch List';
  private static final String NAME_RESOLVED = 'Sync Resolved';
  private static final String NAME_NO_CSM = 'Sync No CSM';
  private static final Integer ID_LENGTH = 15;
  private static final Date DAY_ONE = RedAccountComplianceAlertTestData.MONDAY;

  @TestSetup
  static void testData() {
    RedAccountComplianceAlertTestData.createUsers();
    Id csmId = RedAccountComplianceAlertTestData.loadUsers()
      .get(RedAccountComplianceAlertTestData.CSM)
      .Id;
    RedAccountComplianceAlertTestData.createRedAccounts(
      csmId,
      new List<String>{ NAME_CANCEL },
      RedAccountComplianceAlertTestData.STATUS_CANCEL_75
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      csmId,
      new List<String>{ NAME_DOWNGRADE },
      RedAccountComplianceAlertTestData.STATUS_DOWNGRADE_50
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      csmId,
      new List<String>{ NAME_WATCH_LIST },
      RedAccountComplianceAlertTestData.STATUS_WATCH_LIST
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      csmId,
      new List<String>{ NAME_RESOLVED },
      RedAccountComplianceAlertTestData.STATUS_RESOLVED_SAVED
    );
    RedAccountComplianceAlertTestData.createRedAccounts(
      null,
      new List<String>{ NAME_NO_CSM },
      RedAccountComplianceAlertTestData.STATUS_CANCEL_75
    );
  }

  private static RedAccountComplianceAlertSync sync(Date today) {
    return new RedAccountComplianceAlertSync(
      RedAccountComplianceAlertConfig.load(),
      today
    );
  }

  private static Red_Account__c redAccount(String accountName) {
    return [
      SELECT Id, Status__c, EscalatedAccount__c
      FROM Red_Account__c
      WHERE EscalatedAccount__r.Name = :accountName
    ];
  }

  private static Id fakeId(Schema.SObjectType sObjectType) {
    String prefix = sObjectType.getDescribe().getKeyPrefix();
    return Id.valueOf(prefix + '1'.leftPad(ID_LENGTH - prefix.length(), '0'));
  }

  @IsTest
  static void shouldOpenRowsOnlyForNonCompliantRedAccountsWhenSyncRuns() {
    RedAccountComplianceAlertSync alertSync = sync(DAY_ONE);

    Test.startTest();
    alertSync.run();
    Test.stopTest();

    String scopeMessage = 'Only % status Red Accounts with both links blank may get a row, with or without a CSM.';
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.areEqual(
      new Set<String>{ NAME_CANCEL, NAME_DOWNGRADE, NAME_NO_CSM },
      rows.keySet(),
      scopeMessage
    );
    Assert.areEqual(3, alertSync.openedCount, scopeMessage);
    RedAccountComplianceAlert__c row = rows.get(NAME_CANCEL);
    Red_Account__c cancel = redAccount(NAME_CANCEL);
    Assert.areEqual(
      RedAccountComplianceAlertSync.uniqueKey(cancel.Id, DAY_ONE),
      row.UniqueKey__c,
      scopeMessage
    );
    Assert.areEqual(DAY_ONE, row.OpenedDate__c, scopeMessage);
    Assert.areEqual(0, row.AlertsSent__c, scopeMessage);
    Assert.areEqual(cancel.Id, row.RedAccount__c, scopeMessage);
    Assert.areEqual(
      RedAccountComplianceAlertTestData.loadUsers()
        .get(RedAccountComplianceAlertTestData.CSM)
        .Id,
      row.Csm__c,
      scopeMessage
    );
    Assert.isNull(rows.get(NAME_NO_CSM).Csm__c, scopeMessage);
  }

  @IsTest
  static void shouldNotDuplicateRowsWhenSyncRunsAgain() {
    sync(DAY_ONE).run();
    RedAccountComplianceAlertSync secondSync = sync(DAY_ONE.addDays(1));

    Test.startTest();
    secondSync.run();
    Test.stopTest();

    String duplicateMessage = 'A Red Account that stays non-compliant must keep its one open row.';
    Assert.areEqual(
      3,
      [SELECT COUNT() FROM RedAccountComplianceAlert__c],
      duplicateMessage
    );
    Assert.areEqual(0, secondSync.openedCount, duplicateMessage);
    Assert.areEqual(0, secondSync.closedCount, duplicateMessage);
  }

  @IsTest
  static void shouldCloseRowAsNoLongerRedWhenStatusLeavesPercentList() {
    sync(DAY_ONE).run();
    Red_Account__c cancel = redAccount(NAME_CANCEL);
    cancel.Status__c = RedAccountComplianceAlertTestData.STATUS_RESOLVED_SAVED;
    RedAccountComplianceAlertTestData.updateRedAccountsWithoutTriggers(
      new List<Red_Account__c>{ cancel }
    );
    RedAccountComplianceAlertSync secondSync = sync(DAY_ONE.addDays(1));

    Test.startTest();
    secondSync.run();
    Test.stopTest();

    String closedMessage = 'A row whose Red Account was resolved must close as NO_LONGER_RED; others stay open.';
    Map<String, RedAccountComplianceAlert__c> rows = RedAccountComplianceAlertTestData.rowsByAccountName();
    Assert.areEqual(1, secondSync.closedCount, closedMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_LONGER_RED,
      rows.get(NAME_CANCEL).CloseReason__c,
      closedMessage
    );
    Assert.areEqual(
      DAY_ONE.addDays(1),
      rows.get(NAME_CANCEL).ClosedDate__c,
      closedMessage
    );
    Assert.isNull(rows.get(NAME_DOWNGRADE).ClosedDate__c, closedMessage);
  }

  @IsTest
  static void shouldChooseCloseReasonFromLinkFields() {
    Red_Account__c withCase = new Red_Account__c(
      Related_Case__c = fakeId(Case.SObjectType)
    );
    Red_Account__c withRenewal = new Red_Account__c(
      Related_Renewal_Opportunity__c = fakeId(Opportunity.SObjectType)
    );

    Test.startTest();
    String caseReason = RedAccountComplianceAlertSync.closeReasonFor(withCase);
    String renewalReason = RedAccountComplianceAlertSync.closeReasonFor(
      withRenewal
    );
    String blankReason = RedAccountComplianceAlertSync.closeReasonFor(
      new Red_Account__c()
    );
    String deletedReason = RedAccountComplianceAlertSync.closeReasonFor(null);
    Test.stopTest();

    String reasonMessage = 'A filled link means COMPLIANT; anything else (status change, end date, deletion) NO_LONGER_RED.';
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_COMPLIANT,
      caseReason,
      reasonMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_COMPLIANT,
      renewalReason,
      reasonMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_LONGER_RED,
      blankReason,
      reasonMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_LONGER_RED,
      deletedReason,
      reasonMessage
    );
  }

  @IsTest
  static void shouldOpenNewRowWhenRedAccountIsNonCompliantAgain() {
    sync(DAY_ONE).run();
    Red_Account__c cancel = redAccount(NAME_CANCEL);
    cancel.Status__c = RedAccountComplianceAlertTestData.STATUS_WATCH_LIST;
    RedAccountComplianceAlertTestData.updateRedAccountsWithoutTriggers(
      new List<Red_Account__c>{ cancel }
    );
    sync(DAY_ONE.addDays(1)).run();
    cancel.Status__c = RedAccountComplianceAlertTestData.STATUS_CANCEL_75;
    RedAccountComplianceAlertTestData.updateRedAccountsWithoutTriggers(
      new List<Red_Account__c>{ cancel }
    );
    RedAccountComplianceAlertSync thirdSync = sync(DAY_ONE.addDays(2));

    Test.startTest();
    thirdSync.run();
    Test.stopTest();

    String periodMessage = 'A new non-compliant period must get a new row keyed by its opened date; the old row keeps its history.';
    List<RedAccountComplianceAlert__c> rows = [
      SELECT UniqueKey__c, ClosedDate__c, OpenedDate__c
      FROM RedAccountComplianceAlert__c
      WHERE RedAccount__c = :cancel.Id
      ORDER BY OpenedDate__c
    ];
    Assert.areEqual(1, thirdSync.openedCount, periodMessage);
    Assert.areEqual(2, rows.size(), periodMessage);
    Assert.isNotNull(rows[0].ClosedDate__c, periodMessage);
    Assert.isNull(rows[1].ClosedDate__c, periodMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSync.uniqueKey(cancel.Id, DAY_ONE.addDays(2)),
      rows[1].UniqueKey__c,
      periodMessage
    );
  }

  @IsTest
  static void shouldWaitForCsmWhenLatestRowWasClosedAsNoCsm() {
    sync(DAY_ONE).run();
    RedAccountComplianceAlert__c noCsmRow = RedAccountComplianceAlertTestData.rowsByAccountName()
      .get(NAME_NO_CSM);
    update new RedAccountComplianceAlert__c(
      Id = noCsmRow.Id,
      ClosedDate__c = DAY_ONE,
      CloseReason__c = RedAccountComplianceAlertSync.REASON_NO_CSM
    );
    RedAccountComplianceAlertSync waitingSync = sync(DAY_ONE.addDays(1));
    waitingSync.run();
    Red_Account__c noCsm = redAccount(NAME_NO_CSM);
    Id csmId = RedAccountComplianceAlertTestData.loadUsers()
      .get(RedAccountComplianceAlertTestData.CSM)
      .Id;
    Triggers.except(RedAccountComplianceAlertTestData.ACCOUNT_BEFORE_HANDLER);
    Triggers.except(RedAccountComplianceAlertTestData.ACCOUNT_AFTER_HANDLER);
    update new Account(Id = noCsm.EscalatedAccount__c, CSM__c = csmId);
    RedAccountComplianceAlertSync assignedSync = sync(DAY_ONE.addDays(2));

    Test.startTest();
    assignedSync.run();
    Test.stopTest();

    String waitMessage = 'No new row may open while the Account still has no CSM; one opens once a CSM is assigned.';
    Assert.areEqual(1, waitingSync.waitingForRecipientCount, waitMessage);
    Assert.areEqual(0, waitingSync.openedCount, waitMessage);
    Assert.areEqual(1, assignedSync.openedCount, waitMessage);
    Assert.areEqual(
      2,
      [
        SELECT COUNT()
        FROM RedAccountComplianceAlert__c
        WHERE RedAccount__c = :noCsm.Id
      ],
      waitMessage
    );
  }

  @IsTest
  static void shouldWaitForManagerOnlyWhileManagerIsUnreachable() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    User csmOfInactiveManager = users.get(
      RedAccountComplianceAlertTestData.CSM_OF_INACTIVE_MANAGER
    );
    RedAccountComplianceAlert__c closedNoManager = new RedAccountComplianceAlert__c(
      CloseReason__c = RedAccountComplianceAlertSync.REASON_NO_MANAGER
    );
    Red_Account__c managerInactive = new Red_Account__c(
      EscalatedAccount__r = new Account(CSM__r = csmOfInactiveManager)
    );
    Red_Account__c managerActive = new Red_Account__c(
      EscalatedAccount__r = new Account(
        CSM__r = users.get(RedAccountComplianceAlertTestData.CSM)
      )
    );

    Test.startTest();
    Boolean isWaitingInactive = RedAccountComplianceAlertSync.isWaitingForRecipient(
      closedNoManager,
      managerInactive
    );
    Boolean isWaitingActive = RedAccountComplianceAlertSync.isWaitingForRecipient(
      closedNoManager,
      managerActive
    );
    Boolean isWaitingCompliant = RedAccountComplianceAlertSync.isWaitingForRecipient(
      new RedAccountComplianceAlert__c(
        CloseReason__c = RedAccountComplianceAlertSync.REASON_COMPLIANT
      ),
      managerInactive
    );
    Test.stopTest();

    String waitMessage = 'A NO_MANAGER row blocks a new row only while the manager is unreachable; other reasons never block.';
    Assert.isTrue(isWaitingInactive, waitMessage);
    Assert.isFalse(isWaitingActive, waitMessage);
    Assert.isFalse(isWaitingCompliant, waitMessage);
  }
}
