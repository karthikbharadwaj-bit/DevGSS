@IsTest
private class Test_RedAccountComplianceAlertSelector {
  private static final String NAME_CANCEL = 'Selector Cancel';
  private static final String NAME_DOWNGRADE = 'Selector Downgrade';
  private static final String NAME_WATCH_LIST = 'Selector Watch List';
  private static final String NAME_ENDED = 'Selector Ended';

  @TestSetup
  static void testData() {
    RedAccountComplianceAlertTestData.createUsers();
    Id csmId = RedAccountComplianceAlertTestData.loadUsers()
      .get(RedAccountComplianceAlertTestData.CSM)
      .Id;
    RedAccountComplianceAlertTestData.createRedAccounts(
      csmId,
      new List<String>{ NAME_CANCEL, NAME_ENDED },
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
    Red_Account__c ended = [
      SELECT Id
      FROM Red_Account__c
      WHERE EscalatedAccount__r.Name = :NAME_ENDED
    ];
    ended.Red_End_Date__c = Date.today();
    RedAccountComplianceAlertTestData.updateRedAccountsWithoutTriggers(
      new List<Red_Account__c>{ ended }
    );
  }

  @IsTest
  static void shouldSelectOnlyRedAccountsWithPercentStatusAndNoEndDate() {
    Id managerId = RedAccountComplianceAlertTestData.loadUsers()
      .get(RedAccountComplianceAlertTestData.MANAGER)
      .Id;

    Test.startTest();
    List<Red_Account__c> redAccounts = (List<Red_Account__c>) new RedAccountComplianceAlertSelector()
      .selectNonCompliantRedAccounts(
        RedAccountComplianceAlertConfig.load().percentStatuses
      )
      .executeQuery();
    Test.stopTest();

    String scopeMessage = 'Only open Red Accounts with a % status and both links blank may qualify, with the CSM loaded.';
    Set<String> accountNames = new Set<String>();
    for (Red_Account__c redAccount : redAccounts) {
      accountNames.add(redAccount.EscalatedAccount__r.Name);
      Assert.areEqual(
        RedAccountComplianceAlertTestData.CSM,
        redAccount.EscalatedAccount__r.CSM__r.Name,
        scopeMessage
      );
      Assert.areEqual(
        managerId,
        redAccount.EscalatedAccount__r.CSM__r.ManagerId,
        scopeMessage
      );
    }
    Assert.areEqual(
      new Set<String>{ NAME_CANCEL, NAME_DOWNGRADE },
      accountNames,
      scopeMessage
    );
  }

  @IsTest
  static void shouldLoadManagerWhenSelectingUsers() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    User csm = users.get(RedAccountComplianceAlertTestData.CSM);

    Test.startTest();
    List<User> loaded = (List<User>) new RedAccountComplianceAlertSelector()
      .selectUsersWithManagerByIds(new Set<Id>{ csm.Id })
      .executeQuery();
    Test.stopTest();

    String managerMessage = 'The CSM must come back with the manager reachability fields.';
    Assert.areEqual(1, loaded.size(), managerMessage);
    Assert.areEqual(
      users.get(RedAccountComplianceAlertTestData.MANAGER).Id,
      loaded[0].Manager.Id,
      managerMessage
    );
    Assert.isTrue(loaded[0].Manager.IsActive, managerMessage);
    Assert.isNotNull(loaded[0].Manager.Email, managerMessage);
  }

  @IsTest
  static void shouldReturnOpenRowsAndLatestClosedRowFirst() {
    Red_Account__c redAccount = [
      SELECT Id, EscalatedAccount__c
      FROM Red_Account__c
      WHERE EscalatedAccount__r.Name = :NAME_CANCEL
    ];
    Date today = Date.today();
    insert new List<RedAccountComplianceAlert__c>{
      new RedAccountComplianceAlert__c(
        RedAccount__c = redAccount.Id,
        Account__c = redAccount.EscalatedAccount__c,
        UniqueKey__c = RedAccountComplianceAlertSync.uniqueKey(
          redAccount.Id,
          today.addDays(-10)
        ),
        OpenedDate__c = today.addDays(-10),
        ClosedDate__c = today.addDays(-9),
        CloseReason__c = RedAccountComplianceAlertSync.REASON_COMPLIANT
      ),
      new RedAccountComplianceAlert__c(
        RedAccount__c = redAccount.Id,
        Account__c = redAccount.EscalatedAccount__c,
        UniqueKey__c = RedAccountComplianceAlertSync.uniqueKey(
          redAccount.Id,
          today.addDays(-5)
        ),
        OpenedDate__c = today.addDays(-5),
        ClosedDate__c = today.addDays(-4),
        CloseReason__c = RedAccountComplianceAlertSync.REASON_NO_CSM
      ),
      new RedAccountComplianceAlert__c(
        RedAccount__c = redAccount.Id,
        Account__c = redAccount.EscalatedAccount__c,
        UniqueKey__c = RedAccountComplianceAlertSync.uniqueKey(
          redAccount.Id,
          today
        ),
        OpenedDate__c = today
      )
    };

    Test.startTest();
    List<RedAccountComplianceAlert__c> openRows = (List<RedAccountComplianceAlert__c>) new RedAccountComplianceAlertSelector()
      .selectOpen()
      .executeQuery();
    List<RedAccountComplianceAlert__c> closedRows = (List<RedAccountComplianceAlert__c>) new RedAccountComplianceAlertSelector()
      .selectClosedByRedAccountIds(new Set<Id>{ redAccount.Id })
      .executeQuery();
    Test.stopTest();

    String rowMessage = 'Open rows must carry the Red Account and its current CSM; closed rows must be newest first.';
    Assert.areEqual(1, openRows.size(), rowMessage);
    Assert.areEqual(
      RedAccountComplianceAlertTestData.STATUS_CANCEL_75,
      openRows[0].RedAccount__r.Status__c,
      rowMessage
    );
    Assert.isNotNull(
      openRows[0].RedAccount__r.EscalatedAccount__r.CSM__c,
      rowMessage
    );
    Assert.areEqual(NAME_CANCEL, openRows[0].Account__r.Name, rowMessage);
    Assert.areEqual(2, closedRows.size(), rowMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_CSM,
      closedRows[0].CloseReason__c,
      rowMessage
    );
  }

  @IsTest
  static void shouldFindNoActiveRunWhenNothingIsQueued() {
    Test.startTest();
    List<AsyncApexJob> jobs = (List<AsyncApexJob>) new RedAccountComplianceAlertSelector()
      .selectActiveQueueableJobsByClassName(
        RedAccountComplianceAlertQueueable.class.getName()
      )
      .executeQuery();
    Test.stopTest();

    Assert.isTrue(jobs.isEmpty(), 'No run is active before one is queued.');
  }
}
