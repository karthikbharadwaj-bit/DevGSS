@IsTest
private class Test_RedAccountComplianceCardBuilder {
  private static final String NAME_ACME = 'Acme Corp';
  private static final String NAME_GLOBEX = 'Globex';
  private static final String NAME_INITECH = 'Initech';
  private static final String NAME_WITH_MARKDOWN = 'Acme [EU] *Smith_&_Co~ `1` \\';
  private static final String ESCAPED_NAME = 'Acme \\[EU\\] \\*Smith\\_&\\_Co\\~ \\`1\\` \\\\';
  private static final String STATUS_CANCEL = RedAccountComplianceAlertTestData.STATUS_CANCEL_75;
  private static final String STATUS_DOWNGRADE = RedAccountComplianceAlertTestData.STATUS_DOWNGRADE_50;
  private static final String RED_ACCOUNT_PATH_PREFIX = '/lightning/r/Red_Account__c/';
  private static final String RED_ACCOUNT_PATH_SUFFIX = '/view';
  private static final String OPEN_ALERTS_PATH = '/lightning/o/RedAccountComplianceAlert__c/list?filterName=Open_Alerts';
  private static final String LIST_START = '​\n\n';
  private static final String LIST_ITEM_SEPARATOR = '\n\n';
  private static final Integer ID_LENGTH = 15;
  private static final Date STEP_ONE = Date.newInstance(2026, 11, 23);
  private static final Date STEP_TWO = Date.newInstance(2026, 11, 25);
  private static Integer fakeIdCounter = 0;

  @TestSetup
  static void testData() {
    RedAccountComplianceAlertTestData.createUsers();
  }

  private static Id fakeId(Schema.SObjectType sObjectType) {
    fakeIdCounter++;
    String prefix = sObjectType.getDescribe().getKeyPrefix();
    return Id.valueOf(
      prefix +
      String.valueOf(fakeIdCounter).leftPad(ID_LENGTH - prefix.length(), '0')
    );
  }

  private static String redAccountUrl(Id redAccountId) {
    return URL.getOrgDomainUrl().toExternalForm() +
      RED_ACCOUNT_PATH_PREFIX +
      redAccountId +
      RED_ACCOUNT_PATH_SUFFIX;
  }

  private static String line(String linkText, Id redAccountId, String status) {
    String link = '[' + linkText + '](' + redAccountUrl(redAccountId) + ')';
    return String.format(
      System.Label.RedAccountComplianceAlertRedAccountLine,
      new List<Object>{ link, status }
    );
  }

  private static RedAccountComplianceAlert__c row(
    String accountName,
    String status,
    Date stepOne,
    Date stepTwo
  ) {
    Id redAccountId = fakeId(Red_Account__c.SObjectType);
    return new RedAccountComplianceAlert__c(
      Id = fakeId(RedAccountComplianceAlert__c.SObjectType),
      RedAccount__c = redAccountId,
      RedAccount__r = new Red_Account__c(Id = redAccountId, Status__c = status),
      Account__r = new Account(Name = accountName),
      Step1SentDate__c = stepOne,
      Step2SentDate__c = stepTwo
    );
  }

  private static RedAccountComplianceAlertRouter.Route route(
    RedAccountComplianceAlert__c alertRow,
    Map<String, User> users,
    String csmName,
    String recipientName,
    Integer level
  ) {
    return new RedAccountComplianceAlertRouter.Route(
      alertRow,
      users.get(csmName),
      users.get(recipientName),
      level
    );
  }

  private static RedAccountComplianceCardBuilder builder(
    Integer maxListedAccounts
  ) {
    return new RedAccountComplianceCardBuilder(
      new RedAccountComplianceAlertConfig(
        new RedAccountComplianceAlertSettings__c(
          MaxAccountsPerCard__c = maxListedAccounts
        )
      ),
      RedAccountComplianceAlertTestData.MONDAY
    );
  }

  @IsTest
  static void shouldBuildOneCsmCardListingRedAccountsSortedByName() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    RedAccountComplianceAlert__c globex = row(
      NAME_GLOBEX,
      STATUS_DOWNGRADE,
      null,
      null
    );
    RedAccountComplianceAlert__c acme = row(
      NAME_ACME,
      STATUS_CANCEL,
      null,
      null
    );
    String csm = RedAccountComplianceAlertTestData.CSM;
    List<RedAccountComplianceAlertRouter.Route> routes = new List<RedAccountComplianceAlertRouter.Route>{
      route(
        globex,
        users,
        csm,
        csm,
        RedAccountComplianceAlertRouter.LEVEL_FIRST
      ),
      route(acme, users, csm, csm, RedAccountComplianceAlertRouter.LEVEL_FIRST)
    };

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = builder(10)
      .build(routes);
    Test.stopTest();

    String cardMessage = 'Both Red Accounts of one CSM must share one blue card with the requirement text.';
    String lineMessage = 'Listed mode must send one markdown value: a zero-width space, a blank line, then one link per Red Account.';
    Assert.areEqual(1, deliveries.size(), cardMessage);
    RedAccountComplianceCardBuilder.Notification notification = deliveries[0]
      .notification;
    Assert.areEqual(
      RedAccountComplianceCardBuilder.NOTIFICATION_TYPE,
      notification.notificationType,
      cardMessage
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.RECIPIENT_TYPE_CSM,
      notification.recipientType,
      cardMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_FIRST,
      notification.escalationLevel,
      cardMessage
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.idempotencyKey(
        users.get(csm).Id,
        RedAccountComplianceAlertTestData.MONDAY
      ),
      notification.idempotencyKey,
      cardMessage
    );
    Assert.areEqual(
      String.valueOf(users.get(csm).Id) + ':2026-12-07',
      notification.idempotencyKey,
      cardMessage
    );
    Assert.areEqual('2026-12-07', notification.alertDate, cardMessage);
    Assert.areEqual(2, notification.redAccountCount, cardMessage);
    Assert.areEqual(
      users.get(csm).Email,
      notification.recipient.email,
      cardMessage
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.CARD_STYLE_ACCENT,
      notification.card.style,
      cardMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertTitle,
      notification.card.title,
      cardMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertText,
      notification.card.text,
      cardMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertCsmLabel,
      notification.card.csmLabel,
      cardMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertRedAccountsLabel,
      notification.card.redAccountsLabel,
      cardMessage
    );
    Assert.isTrue(notification.card.actions.isEmpty(), cardMessage);
    Assert.areEqual(1, notification.card.sections.size(), cardMessage);
    RedAccountComplianceCardBuilder.Section section = notification.card.sections[0];
    Assert.areEqual(users.get(csm).Name, section.csmName, cardMessage);
    Assert.isNull(section.note, cardMessage);
    Assert.areEqual(2, section.redAccountCount, cardMessage);
    Assert.areEqual(0, section.moreCount, cardMessage);
    Assert.isNull(section.moreText, cardMessage);
    Assert.areEqual(
      new List<String>{
        LIST_START +
        line(NAME_ACME, acme.RedAccount__c, STATUS_CANCEL) +
        LIST_ITEM_SEPARATOR +
        line(NAME_GLOBEX, globex.RedAccount__c, STATUS_DOWNGRADE)
      },
      section.redAccountLines,
      lineMessage
    );
    Assert.areEqual(
      acme.RedAccount__c,
      section.redAccounts[0].redAccountId,
      lineMessage
    );
    Assert.areEqual(NAME_ACME, section.redAccounts[0].accountName, lineMessage);
    Assert.areEqual(STATUS_CANCEL, section.redAccounts[0].status, lineMessage);
    Assert.areEqual(
      redAccountUrl(acme.RedAccount__c),
      section.redAccounts[0].url,
      lineMessage
    );
    Assert.areEqual(2, deliveries[0].rowAdvances.size(), cardMessage);
  }

  @IsTest
  static void shouldUseReminderWhenCardHasSecondNotification() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    String csm = RedAccountComplianceAlertTestData.CSM;
    List<RedAccountComplianceAlertRouter.Route> routes = new List<RedAccountComplianceAlertRouter.Route>{
      route(
        row(NAME_ACME, STATUS_CANCEL, null, null),
        users,
        csm,
        csm,
        RedAccountComplianceAlertRouter.LEVEL_FIRST
      ),
      route(
        row(NAME_GLOBEX, STATUS_CANCEL, STEP_ONE, null),
        users,
        csm,
        csm,
        RedAccountComplianceAlertRouter.LEVEL_SECOND
      )
    };

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = builder(10)
      .build(routes);
    Test.stopTest();

    String levelMessage = 'A card takes its highest level (yellow reminder) while each row keeps its own level.';
    RedAccountComplianceCardBuilder.Notification notification = deliveries[0]
      .notification;
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_SECOND,
      notification.escalationLevel,
      levelMessage
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.CARD_STYLE_WARNING,
      notification.card.style,
      levelMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertReminderText,
      notification.card.text,
      levelMessage
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.RECIPIENT_TYPE_CSM,
      notification.recipientType,
      levelMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_FIRST,
      deliveries[0].rowAdvances[0].level,
      levelMessage
    );
    Assert.areEqual(
      RedAccountComplianceAlertRouter.LEVEL_SECOND,
      deliveries[0].rowAdvances[1].level,
      levelMessage
    );
  }

  @IsTest
  static void shouldGiveManagerOneSectionPerCsmWithNotifiedNote() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    String manager = RedAccountComplianceAlertTestData.MANAGER;
    List<RedAccountComplianceAlertRouter.Route> routes = new List<RedAccountComplianceAlertRouter.Route>{
      route(
        row(NAME_GLOBEX, STATUS_CANCEL, STEP_ONE, STEP_TWO),
        users,
        RedAccountComplianceAlertTestData.OTHER_CSM,
        manager,
        RedAccountComplianceAlertRouter.LEVEL_MANAGER
      ),
      route(
        row(NAME_ACME, STATUS_CANCEL, STEP_ONE, STEP_TWO),
        users,
        RedAccountComplianceAlertTestData.CSM,
        manager,
        RedAccountComplianceAlertRouter.LEVEL_MANAGER
      ),
      route(
        row(NAME_INITECH, STATUS_CANCEL, STEP_ONE, STEP_TWO),
        users,
        RedAccountComplianceAlertTestData.CSM,
        manager,
        RedAccountComplianceAlertRouter.LEVEL_MANAGER
      )
    };

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = builder(10)
      .build(routes);
    Test.stopTest();

    String managerMessage = 'Notification 3 is one red card to the manager with a section per CSM, sorted by CSM name.';
    String noteMessage = 'Each escalated section must say when its CSM was notified.';
    RedAccountComplianceCardBuilder.Notification notification = deliveries[0]
      .notification;
    Assert.areEqual(1, deliveries.size(), managerMessage);
    Assert.areEqual(
      RedAccountComplianceCardBuilder.RECIPIENT_TYPE_MANAGER,
      notification.recipientType,
      managerMessage
    );
    Assert.areEqual(
      users.get(manager).Id,
      notification.recipient.sfUserId,
      managerMessage
    );
    Assert.areEqual(
      RedAccountComplianceCardBuilder.CARD_STYLE_ATTENTION,
      notification.card.style,
      managerMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertEscalationTitle,
      notification.card.title,
      managerMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertEscalationText,
      notification.card.text,
      managerMessage
    );
    Assert.areEqual(3, notification.redAccountCount, managerMessage);
    Assert.areEqual(2, notification.card.sections.size(), managerMessage);
    RedAccountComplianceCardBuilder.Section first = notification.card.sections[0];
    Assert.areEqual(
      RedAccountComplianceAlertTestData.CSM,
      first.csmName,
      managerMessage
    );
    Assert.areEqual(2, first.redAccountCount, managerMessage);
    Assert.areEqual(
      RedAccountComplianceAlertTestData.OTHER_CSM,
      notification.card.sections[1].csmName,
      managerMessage
    );
    Assert.areEqual(
      String.format(
        System.Label.RedAccountComplianceAlertCsmNotifiedNote,
        new List<Object>{
          RedAccountComplianceAlertTestData.CSM,
          'Nov 23, 2026',
          'Nov 25, 2026'
        }
      ),
      first.note,
      noteMessage
    );
    Assert.areEqual(
      users.get(manager).Id,
      deliveries[0].rowAdvances[0].recipientId,
      managerMessage
    );
  }

  @IsTest
  static void shouldFallBackToNotifiedTwiceWhenStepDatesAreMissing() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    List<RedAccountComplianceAlertRouter.Route> routes = new List<RedAccountComplianceAlertRouter.Route>{
      route(
        row(NAME_ACME, STATUS_CANCEL, null, null),
        users,
        RedAccountComplianceAlertTestData.CSM,
        RedAccountComplianceAlertTestData.MANAGER,
        RedAccountComplianceAlertRouter.LEVEL_MANAGER
      )
    };

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = builder(10)
      .build(routes);
    Test.stopTest();

    Assert.areEqual(
      String.format(
        System.Label.RedAccountComplianceAlertCsmNotifiedTwiceNote,
        new List<Object>{ RedAccountComplianceAlertTestData.CSM }
      ),
      deliveries[0].notification.card.sections[0].note,
      'Without step dates the note must still say the CSM was notified twice.'
    );
  }

  @IsTest
  static void shouldShowCountsAndListLinkWhenCardExceedsLimit() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    String csm = RedAccountComplianceAlertTestData.CSM;
    List<RedAccountComplianceAlertRouter.Route> routes = new List<RedAccountComplianceAlertRouter.Route>();
    for (
      String accountName : new List<String>{
        NAME_ACME,
        NAME_GLOBEX,
        NAME_INITECH
      }
    ) {
      routes.add(
        route(
          row(accountName, STATUS_CANCEL, null, null),
          users,
          csm,
          csm,
          RedAccountComplianceAlertRouter.LEVEL_FIRST
        )
      );
    }

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = builder(2)
      .build(routes);
    Test.stopTest();

    String countMessage = 'Above the limit a section shows a count, the card links to Open_Alerts, and every row still advances.';
    RedAccountComplianceCardBuilder.Card card = deliveries[0].notification.card;
    RedAccountComplianceCardBuilder.Section section = card.sections[0];
    Assert.isTrue(section.redAccountLines.isEmpty(), countMessage);
    Assert.isTrue(section.redAccounts.isEmpty(), countMessage);
    Assert.areEqual(3, section.redAccountCount, countMessage);
    Assert.areEqual(3, section.moreCount, countMessage);
    Assert.areEqual(
      String.format(
        System.Label.RedAccountComplianceAlertRedAccountCount,
        new List<Object>{ 3 }
      ),
      section.moreText,
      countMessage
    );
    Assert.areEqual(1, card.actions.size(), countMessage);
    Assert.areEqual(
      RedAccountComplianceCardBuilder.ACTION_OPEN_URL,
      card.actions[0].type,
      countMessage
    );
    Assert.areEqual(
      System.Label.RedAccountComplianceAlertOpenAction,
      card.actions[0].label,
      countMessage
    );
    Assert.areEqual(
      URL.getOrgDomainUrl().toExternalForm() + OPEN_ALERTS_PATH,
      card.actions[0].url,
      countMessage
    );
    Assert.areEqual(3, deliveries[0].rowAdvances.size(), countMessage);
  }

  @IsTest
  static void shouldEscapeMarkdownInAccountNames() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    String csm = RedAccountComplianceAlertTestData.CSM;
    RedAccountComplianceAlert__c markdownRow = row(
      NAME_WITH_MARKDOWN,
      STATUS_CANCEL,
      null,
      null
    );
    List<RedAccountComplianceAlertRouter.Route> routes = new List<RedAccountComplianceAlertRouter.Route>{
      route(
        markdownRow,
        users,
        csm,
        csm,
        RedAccountComplianceAlertRouter.LEVEL_FIRST
      )
    };

    Test.startTest();
    List<RedAccountComplianceCardBuilder.Delivery> deliveries = builder(10)
      .build(routes);
    Test.stopTest();

    String escapeMessage = 'Markdown characters in names must be escaped in the line but kept as-is in redAccounts.';
    RedAccountComplianceCardBuilder.Section section = deliveries[0]
      .notification.card.sections[0];
    Assert.areEqual(
      new List<String>{
        LIST_START +
        line(ESCAPED_NAME, markdownRow.RedAccount__c, STATUS_CANCEL)
      },
      section.redAccountLines,
      escapeMessage
    );
    Assert.areEqual(
      NAME_WITH_MARKDOWN,
      section.redAccounts[0].accountName,
      escapeMessage
    );
  }

  @IsTest
  static void shouldSerializeContractFieldNames() {
    Map<String, User> users = RedAccountComplianceAlertTestData.loadUsers();
    String csm = RedAccountComplianceAlertTestData.CSM;
    List<RedAccountComplianceAlertRouter.Route> routes = new List<RedAccountComplianceAlertRouter.Route>{
      route(
        row(NAME_ACME, STATUS_CANCEL, null, null),
        users,
        csm,
        csm,
        RedAccountComplianceAlertRouter.LEVEL_FIRST
      )
    };
    RedAccountComplianceCardBuilder.Notification notification = builder(10)
        .build(routes)[0]
      .notification;

    Test.startTest();
    Map<String, Object> body = (Map<String, Object>) JSON.deserializeUntyped(
      JSON.serialize(
        new RedAccountComplianceCardBuilder.NotificationBatch(
          'run-1',
          new List<RedAccountComplianceCardBuilder.Notification>{ notification }
        )
      )
    );
    Test.stopTest();

    String contractMessage = 'The JSON must use the schema 1.0 field names GCP validates.';
    Map<String, Object> sent = (Map<String, Object>) ((List<Object>) body.get(
      'notifications'
    ))[0];
    Map<String, Object> card = (Map<String, Object>) sent.get('card');
    Map<String, Object> section = (Map<String, Object>) ((List<Object>) card.get(
      'sections'
    ))[0];
    Assert.areEqual('1.0', body.get('schemaVersion'), contractMessage);
    Assert.areEqual(
      'RED_ACCOUNT_COMPLIANCE',
      sent.get('notificationType'),
      contractMessage
    );
    Assert.areEqual('CSM', sent.get('recipientType'), contractMessage);
    Assert.isTrue(sent.containsKey('redAccountCount'), contractMessage);
    Assert.isTrue(
      ((Map<String, Object>) sent.get('recipient')).containsKey('sfUserId'),
      contractMessage
    );
    for (
      String key : new List<String>{
        'style',
        'title',
        'text',
        'csmLabel',
        'redAccountsLabel',
        'sections',
        'actions'
      }
    ) {
      Assert.isTrue(
        card.containsKey(key),
        contractMessage + ' Missing card.' + key
      );
    }
    for (
      String key : new List<String>{
        'escalationLevel',
        'csmName',
        'note',
        'redAccountCount',
        'redAccounts',
        'redAccountLines',
        'moreCount',
        'moreText'
      }
    ) {
      Assert.isTrue(
        section.containsKey(key),
        contractMessage + ' Missing section.' + key
      );
    }
    Map<String, Object> redAccount = (Map<String, Object>) ((List<Object>) section.get(
      'redAccounts'
    ))[0];
    for (
      String key : new List<String>{
        'redAccountId',
        'accountName',
        'status',
        'url'
      }
    ) {
      Assert.isTrue(
        redAccount.containsKey(key),
        contractMessage + ' Missing redAccounts.' + key
      );
    }
  }
}
