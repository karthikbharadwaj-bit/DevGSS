@IsTest
private class Test_RedAccountComplianceAlertRouter {
  private static final Date MONDAY = RedAccountComplianceAlertTestData.MONDAY;
  private static final Date TUESDAY = MONDAY.addDays(1);
  private static final Date WEDNESDAY = MONDAY.addDays(2);
  private static final Date THURSDAY = MONDAY.addDays(3);
  private static final Date FRIDAY = MONDAY.addDays(4);
  private static final Date SATURDAY = MONDAY.addDays(5);
  private static final Date NEXT_MONDAY = MONDAY.addDays(7);
  private static final Integer INTERVAL = 2;

  @TestSetup
  static void testData() {
    RedAccountComplianceAlertTestData.createUsers();
  }

  private static RedAccountComplianceAlert__c row(
    User csm,
    Integer alertsSent,
    Date lastAlertDate
  ) {
    return new RedAccountComplianceAlert__c(
      Csm__c = csm?.Id,
      AlertsSent__c = alertsSent,
      LastAlertDate__c = lastAlertDate
    );
  }

  private static RedAccountComplianceAlertRouter router(Date today) {
    return new RedAccountComplianceAlertRouter(today, null, INTERVAL);
  }

  @IsTest
  static void shouldRouteFirstAndSecondNotificationToCsm() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    User csm = users.get(RedAccountComplianceAlertTestData.CSM);
    RedAccountComplianceAlertRouter alertRouter = router(WEDNESDAY);

    Test.startTest();
    alertRouter.route(
      new List<RedAccountComplianceAlert__c>{
        row(csm, 0, null),
        row(csm, 1, MONDAY)
      },
      new Map<Id, User>(users.values())
    );
    Test.stopTest();

    String routeMessage = 'Notifications 1 and 2 must go to the CSM.';
    Assert.areEqual(2, alertRouter.routes.size(), routeMessage);
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_FIRST,
      alertRouter.routes[0].level,
      routeMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_SECOND,
      alertRouter.routes[1].level,
      routeMessage
    );
    Assert.areEqual(csm.Id, alertRouter.routes[0].recipient.Id, routeMessage);
    Assert.areEqual(csm.Id, alertRouter.routes[1].recipient.Id, routeMessage);
    Assert.isTrue(alertRouter.closedRows.isEmpty(), routeMessage);
  }

  @IsTest
  static void shouldWaitTwoBusinessDaysBetweenNotifications() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    User csm = users.get(RedAccountComplianceAlertTestData.CSM);
    RedAccountComplianceAlertRouter tuesdayRouter = router(TUESDAY);
    RedAccountComplianceAlertRouter fridayRouter = router(FRIDAY);
    RedAccountComplianceAlertRouter mondayRouter = router(NEXT_MONDAY);
    List<RedAccountComplianceAlert__c> rows = new List<RedAccountComplianceAlert__c>{
      row(csm, 1, MONDAY)
    };
    List<RedAccountComplianceAlert__c> thursdayRows = new List<RedAccountComplianceAlert__c>{
      row(csm, 1, THURSDAY)
    };

    Test.startTest();
    tuesdayRouter.route(rows, new Map<Id, User>(users.values()));
    fridayRouter.route(thursdayRows, new Map<Id, User>(users.values()));
    mondayRouter.route(thursdayRows, new Map<Id, User>(users.values()));
    Test.stopTest();

    String intervalMessage = 'A row is due 2 working days after its last notification; weekends do not count.';
    Assert.isTrue(tuesdayRouter.routes.isEmpty(), intervalMessage);
    Assert.areEqual(1, tuesdayRouter.notDueCount, intervalMessage);
    Assert.isTrue(fridayRouter.routes.isEmpty(), intervalMessage);
    Assert.areEqual(1, mondayRouter.routes.size(), intervalMessage);
  }

  @IsTest
  static void shouldEscalateToManagerAtNotificationThree() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    RedAccountComplianceAlertRouter alertRouter = router(WEDNESDAY);

    Test.startTest();
    alertRouter.route(
      new List<RedAccountComplianceAlert__c>{
        row(users.get(RedAccountComplianceAlertTestData.CSM), 2, MONDAY)
      },
      new Map<Id, User>(users.values())
    );
    Test.stopTest();

    String escalationMessage = 'After two CSM notifications the third must go to the CSM\'s manager.';
    Assert.areEqual(1, alertRouter.routes.size(), escalationMessage);
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_MANAGER,
      alertRouter.routes[0].level,
      escalationMessage
    );
    Assert.areEqual(
      users.get(RedAccountComplianceAlertTestData.MANAGER).Id,
      alertRouter.routes[0].recipient.Id,
      escalationMessage
    );
    Assert.areEqual(
      users.get(RedAccountComplianceAlertTestData.CSM).Id,
      alertRouter.routes[0].csm.Id,
      escalationMessage
    );
  }

  @IsTest
  static void shouldLeaveRowOpenAndSilentAfterNotificationThree() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    RedAccountComplianceAlertRouter alertRouter = router(NEXT_MONDAY);

    Test.startTest();
    alertRouter.route(
      new List<RedAccountComplianceAlert__c>{
        row(users.get(RedAccountComplianceAlertTestData.CSM), 3, MONDAY)
      },
      new Map<Id, User>(users.values())
    );
    Test.stopTest();

    String silentMessage = 'A row that reached notification 3 gets nothing more and is not closed by routing.';
    Assert.isTrue(alertRouter.routes.isEmpty(), silentMessage);
    Assert.isTrue(alertRouter.closedRows.isEmpty(), silentMessage);
  }

  @IsTest
  static void shouldCloseRowAsNoCsmWhenCsmIsMissingOrInactive() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    User inactiveCsm = users.get(
      RedAccountComplianceAlertTestData.INACTIVE_CSM
    );
    RedAccountComplianceAlertRouter alertRouter = router(MONDAY);

    Test.startTest();
    alertRouter.route(
      new List<RedAccountComplianceAlert__c>{
        row(inactiveCsm, 0, null),
        row(null, 2, null)
      },
      new Map<Id, User>(users.values())
    );
    Test.stopTest();

    String noCsmMessage = 'A missing or inactive CSM must close the row as NO_CSM and be counted for the log.';
    Assert.isTrue(alertRouter.routes.isEmpty(), noCsmMessage);
    Assert.areEqual(2, alertRouter.closedRows.size(), noCsmMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_CSM,
      alertRouter.closedRows[0].CloseReason__c,
      noCsmMessage
    );
    Assert.areEqual(
      MONDAY,
      alertRouter.closedRows[0].ClosedDate__c,
      noCsmMessage
    );
    Assert.areEqual(
      1,
      alertRouter.unreachableToRowCount.get(
        RedAccountComplianceAlertSync.REASON_NO_CSM + ': ' + inactiveCsm.Name
      ),
      noCsmMessage
    );
  }

  @IsTest
  static void shouldCloseRowAsNoManagerOnlyAtNotificationThree() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    User csmOfInactiveManager = users.get(
      RedAccountComplianceAlertTestData.CSM_OF_INACTIVE_MANAGER
    );
    User csmWithoutManager = users.get(
      RedAccountComplianceAlertTestData.CSM_WITHOUT_MANAGER
    );
    RedAccountComplianceAlertRouter alertRouter = router(MONDAY);

    Test.startTest();
    alertRouter.route(
      new List<RedAccountComplianceAlert__c>{
        row(csmOfInactiveManager, 0, null),
        row(csmOfInactiveManager, 2, null),
        row(csmWithoutManager, 2, null)
      },
      new Map<Id, User>(users.values())
    );
    Test.stopTest();

    String noManagerMessage = 'The CSM still gets notifications 1 and 2; notification 3 closes the row when the manager is unreachable.';
    Assert.areEqual(1, alertRouter.routes.size(), noManagerMessage);
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_FIRST,
      alertRouter.routes[0].level,
      noManagerMessage
    );
    Assert.areEqual(2, alertRouter.closedRows.size(), noManagerMessage);
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_MANAGER,
      alertRouter.closedRows[0].CloseReason__c,
      noManagerMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertSync.REASON_NO_MANAGER,
      alertRouter.closedRows[1].CloseReason__c,
      noManagerMessage
    );
  }

  @IsTest
  static void shouldSkipRowWhenAlreadyAlertedToday() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    RedAccountComplianceAlertRouter alertRouter = router(MONDAY);

    Test.startTest();
    alertRouter.route(
      new List<RedAccountComplianceAlert__c>{
        row(users.get(RedAccountComplianceAlertTestData.CSM), 1, MONDAY)
      },
      new Map<Id, User>(users.values())
    );
    Test.stopTest();

    String onceADayMessage = 'A row already alerted today must not get a second notification the same day.';
    Assert.isTrue(alertRouter.routes.isEmpty(), onceADayMessage);
    Assert.isTrue(alertRouter.closedRows.isEmpty(), onceADayMessage);
  }

  @IsTest
  static void shouldRouteToAccountsCurrentCsmWhenCsmChanged() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    User currentCsm = users.get(RedAccountComplianceAlertTestData.CSM);
    RedAccountComplianceAlert__c reassigned = row(
      users.get(RedAccountComplianceAlertTestData.OTHER_CSM),
      0,
      null
    );
    reassigned.RedAccount__r = new Red_Account__c(
      EscalatedAccount__r = new Account(CSM__c = currentCsm.Id)
    );
    RedAccountComplianceAlertRouter alertRouter = router(MONDAY);

    Test.startTest();
    alertRouter.route(
      new List<RedAccountComplianceAlert__c>{ reassigned },
      new Map<Id, User>(users.values())
    );
    Test.stopTest();

    String currentMessage = 'Notifications must go to the Account\'s current CSM, not the CSM stored when the row opened.';
    Assert.areEqual(
      currentCsm.Id,
      alertRouter.routes[0].recipient.Id,
      currentMessage
    );
  }

  @IsTest
  static void shouldTreatOnlyWeekdaysAsWorkingDays() {
    RedAccountComplianceAlertRouter alertRouter = router(MONDAY);

    Test.startTest();
    Boolean isMondayWorking = alertRouter.isWorkingDay(MONDAY);
    Boolean isSaturdayWorking = alertRouter.isWorkingDay(SATURDAY);
    Boolean isSundayWorking = alertRouter.isWorkingDay(SATURDAY.addDays(1));
    Test.stopTest();

    String calendarMessage = 'Weekends never count as working days, whatever the Business Hours say.';
    Assert.isTrue(isMondayWorking, calendarMessage);
    Assert.isFalse(isSaturdayWorking, calendarMessage);
    Assert.isFalse(isSundayWorking, calendarMessage);
  }
}
