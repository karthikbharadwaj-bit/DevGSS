/**
 * Builds the schema 1.0 payload for GCP: one card per recipient per day. A CSM card has one section;
 * a manager card has one section per CSM. Up to MaxAccountsPerCard__c Red Accounts are listed as
 * markdown links; above that each section shows a count and the card links to the Open_Alerts list view.
 */
public inherited sharing class RedAccountComplianceCardBuilder {
  public static final String SCHEMA_VERSION = '1.0';
  public static final String NOTIFICATION_TYPE = 'RED_ACCOUNT_COMPLIANCE';
  public static final String RECIPIENT_TYPE_CSM = 'CSM';
  public static final String RECIPIENT_TYPE_MANAGER = 'MANAGER';
  public static final String ACTION_OPEN_URL = 'OPEN_URL';
  public static final String CARD_STYLE_ACCENT = 'accent';
  public static final String CARD_STYLE_WARNING = 'warning';
  public static final String CARD_STYLE_ATTENTION = 'attention';
  private static final Map<Integer, String> LEVEL_TO_STYLE = new Map<Integer, String>{
    RedAccountComplianceAlertRouter.LEVEL_FIRST => CARD_STYLE_ACCENT,
    RedAccountComplianceAlertRouter.LEVEL_SECOND => CARD_STYLE_WARNING,
    RedAccountComplianceAlertRouter.LEVEL_MANAGER => CARD_STYLE_ATTENTION
  };
  private static final String KEY_SEPARATOR = ':';
  private static final String SORT_SEPARATOR = '\n';
  private static final String ALERT_LIST_PATH = '/lightning/o/RedAccountComplianceAlert__c/list?filterName=Open_Alerts';
  private static final String RED_ACCOUNT_PATH_FORMAT = '/lightning/r/Red_Account__c/{0}/view';
  private static final String MARKDOWN_LINK_FORMAT = '[{0}]({1})';
  private static final String LIST_START = '​\n\n';
  private static final String LIST_ITEM_SEPARATOR = '\n\n';
  private static final String MARKDOWN_ESCAPE = '\\';
  private static final List<String> MARKDOWN_SPECIAL_CHARACTERS = new List<String>{
    MARKDOWN_ESCAPE,
    '[',
    ']',
    '*',
    '_',
    '~',
    '`'
  };
  private static final String NOTE_DATE_FORMAT = 'MMM d, yyyy';

  private final Integer maxListedAccounts;
  private final Date runDate;
  private final String orgUrl;

  public RedAccountComplianceCardBuilder(
    RedAccountComplianceAlertConfig config,
    Date runDate
  ) {
    this.maxListedAccounts = config.maxListedAccounts;
    this.runDate = runDate;
    this.orgUrl = URL.getOrgDomainUrl().toExternalForm();
  }

  public static String idempotencyKey(Id recipientId, Date runDate) {
    return String.valueOf(recipientId) +
      KEY_SEPARATOR +
      String.valueOf(runDate);
  }

  public List<Delivery> build(
    List<RedAccountComplianceAlertRouter.Route> routes
  ) {
    List<Id> recipientIds = new List<Id>();
    Map<Id, List<RedAccountComplianceAlertRouter.Route>> recipientToRoutes = new Map<Id, List<RedAccountComplianceAlertRouter.Route>>();
    for (RedAccountComplianceAlertRouter.Route route : routes) {
      if (!recipientToRoutes.containsKey(route.recipient.Id)) {
        recipientIds.add(route.recipient.Id);
        recipientToRoutes.put(
          route.recipient.Id,
          new List<RedAccountComplianceAlertRouter.Route>()
        );
      }
      recipientToRoutes.get(route.recipient.Id).add(route);
    }
    List<Delivery> deliveries = new List<Delivery>();
    for (Id recipientId : recipientIds) {
      deliveries.add(buildDelivery(recipientToRoutes.get(recipientId)));
    }
    return deliveries;
  }

  private Delivery buildDelivery(
    List<RedAccountComplianceAlertRouter.Route> recipientRoutes
  ) {
    Delivery delivery = new Delivery();
    Integer level = 0;
    for (RedAccountComplianceAlertRouter.Route route : recipientRoutes) {
      level = Math.max(level, route.level);
      delivery.rowAdvances.add(
        new RowAdvance(
          route.row.Id,
          route.level,
          route.csm.Id,
          route.recipient.Id
        )
      );
    }
    delivery.notification = buildNotification(recipientRoutes, level);
    return delivery;
  }

  private Notification buildNotification(
    List<RedAccountComplianceAlertRouter.Route> recipientRoutes,
    Integer level
  ) {
    User recipient = recipientRoutes[0].recipient;
    Notification notification = new Notification();
    notification.recipientType = level ==
      RedAccountComplianceAlertRouter.LEVEL_MANAGER
      ? RECIPIENT_TYPE_MANAGER
      : RECIPIENT_TYPE_CSM;
    notification.escalationLevel = level;
    notification.idempotencyKey = idempotencyKey(recipient.Id, runDate);
    notification.alertDate = String.valueOf(runDate);
    notification.sentAtUtc = Datetime.now();
    notification.recipient = new Person(recipient);
    notification.redAccountCount = recipientRoutes.size();
    notification.card = buildCard(recipientRoutes, level);
    return notification;
  }

  private Card buildCard(
    List<RedAccountComplianceAlertRouter.Route> recipientRoutes,
    Integer level
  ) {
    Card card = new Card();
    card.style = LEVEL_TO_STYLE.get(level);
    card.title = level == RedAccountComplianceAlertRouter.LEVEL_MANAGER
      ? System.Label.RedAccountComplianceAlertEscalationTitle
      : System.Label.RedAccountComplianceAlertTitle;
    card.text = cardText(level);
    card.csmLabel = System.Label.RedAccountComplianceAlertCsmLabel;
    card.redAccountsLabel = System.Label.RedAccountComplianceAlertRedAccountsLabel;
    Boolean isListed = recipientRoutes.size() <= maxListedAccounts;
    card.sections = buildSections(recipientRoutes, isListed);
    if (!isListed) {
      CardAction openAction = new CardAction();
      openAction.type = ACTION_OPEN_URL;
      openAction.label = System.Label.RedAccountComplianceAlertOpenAction;
      openAction.url = orgUrl + ALERT_LIST_PATH;
      card.actions.add(openAction);
    }
    return card;
  }

  private static String cardText(Integer level) {
    if (level == RedAccountComplianceAlertRouter.LEVEL_MANAGER) {
      return System.Label.RedAccountComplianceAlertEscalationText;
    }
    return level == RedAccountComplianceAlertRouter.LEVEL_SECOND
      ? System.Label.RedAccountComplianceAlertReminderText
      : System.Label.RedAccountComplianceAlertText;
  }

  private List<Section> buildSections(
    List<RedAccountComplianceAlertRouter.Route> recipientRoutes,
    Boolean isListed
  ) {
    Map<String, Section> sortKeyToSection = new Map<String, Section>();
    Map<String, List<RedAccountComplianceAlertRouter.Route>> sortKeyToRoutes = new Map<String, List<RedAccountComplianceAlertRouter.Route>>();
    for (RedAccountComplianceAlertRouter.Route route : recipientRoutes) {
      String sortKey = sortKey(route.csm);
      if (!sortKeyToSection.containsKey(sortKey)) {
        Section created = new Section();
        created.escalationLevel = route.level;
        created.csmName = route.csm.Name;
        sortKeyToSection.put(sortKey, created);
        sortKeyToRoutes.put(
          sortKey,
          new List<RedAccountComplianceAlertRouter.Route>()
        );
      }
      Section section = sortKeyToSection.get(sortKey);
      section.escalationLevel = Math.max(section.escalationLevel, route.level);
      sortKeyToRoutes.get(sortKey).add(route);
    }
    List<String> sortKeys = new List<String>(sortKeyToSection.keySet());
    sortKeys.sort();
    List<Section> sections = new List<Section>();
    for (String sortKey : sortKeys) {
      Section section = sortKeyToSection.get(sortKey);
      List<RedAccountComplianceAlertRouter.Route> sectionRoutes = sortKeyToRoutes.get(
        sortKey
      );
      section.note = escalationNote(section, sectionRoutes);
      fillRedAccounts(section, sectionRoutes, isListed);
      sections.add(section);
    }
    return sections;
  }

  private void fillRedAccounts(
    Section section,
    List<RedAccountComplianceAlertRouter.Route> sectionRoutes,
    Boolean isListed
  ) {
    section.redAccountCount = sectionRoutes.size();
    if (!isListed) {
      section.moreCount = section.redAccountCount;
      section.moreText = String.format(
        System.Label.RedAccountComplianceAlertRedAccountCount,
        new List<Object>{ section.redAccountCount }
      );
      return;
    }
    section.moreCount = 0;
    Map<String, RedAccountComplianceAlert__c> nameKeyToRow = new Map<String, RedAccountComplianceAlert__c>();
    for (RedAccountComplianceAlertRouter.Route route : sectionRoutes) {
      nameKeyToRow.put(
        accountName(route.row) + SORT_SEPARATOR + route.row.RedAccount__c,
        route.row
      );
    }
    List<String> nameKeys = new List<String>(nameKeyToRow.keySet());
    nameKeys.sort();
    List<String> lines = new List<String>();
    for (String nameKey : nameKeys) {
      RedAccountLink redAccount = redAccountLink(nameKeyToRow.get(nameKey));
      section.redAccounts.add(redAccount);
      lines.add(redAccountLine(redAccount));
    }
    section.redAccountLines.add(
      LIST_START + String.join(lines, LIST_ITEM_SEPARATOR)
    );
  }

  /**
   * Notification 3 says when the CSM was told. When the section's Red Accounts were notified on different
   * days, the earliest first notification and the latest second notification are shown.
   */
  private static String escalationNote(
    Section section,
    List<RedAccountComplianceAlertRouter.Route> sectionRoutes
  ) {
    if (
      section.escalationLevel != RedAccountComplianceAlertRouter.LEVEL_MANAGER
    ) {
      return null;
    }
    Date firstSent;
    Date secondSent;
    for (RedAccountComplianceAlertRouter.Route route : sectionRoutes) {
      if (route.level != RedAccountComplianceAlertRouter.LEVEL_MANAGER) {
        continue;
      }
      Date stepOne = route.row.Step1SentDate__c;
      Date stepTwo = route.row.Step2SentDate__c;
      firstSent = stepOne != null && (firstSent == null || stepOne < firstSent)
        ? stepOne
        : firstSent;
      secondSent = stepTwo != null &&
        (secondSent == null ||
        stepTwo > secondSent)
        ? stepTwo
        : secondSent;
    }
    if (firstSent == null || secondSent == null) {
      return String.format(
        System.Label.RedAccountComplianceAlertCsmNotifiedTwiceNote,
        new List<Object>{ section.csmName }
      );
    }
    return String.format(
      System.Label.RedAccountComplianceAlertCsmNotifiedNote,
      new List<Object>{
        section.csmName,
        formatDate(firstSent),
        formatDate(secondSent)
      }
    );
  }

  private static String formatDate(Date day) {
    return Datetime.newInstance(day, Time.newInstance(0, 0, 0, 0))
      .format(NOTE_DATE_FORMAT);
  }

  private static String redAccountLine(RedAccountLink redAccount) {
    String link = String.format(
      MARKDOWN_LINK_FORMAT,
      new List<Object>{ escapeMarkdown(redAccount.accountName), redAccount.url }
    );
    if (String.isBlank(redAccount.status)) {
      return link;
    }
    return String.format(
      System.Label.RedAccountComplianceAlertRedAccountLine,
      new List<Object>{ link, escapeMarkdown(redAccount.status) }
    );
  }

  private static String escapeMarkdown(String text) {
    String escaped = text;
    for (String character : MARKDOWN_SPECIAL_CHARACTERS) {
      escaped = escaped.replace(character, MARKDOWN_ESCAPE + character);
    }
    return escaped;
  }

  private RedAccountLink redAccountLink(RedAccountComplianceAlert__c row) {
    RedAccountLink redAccount = new RedAccountLink();
    redAccount.redAccountId = row.RedAccount__c;
    redAccount.accountName = accountName(row);
    redAccount.status = row.RedAccount__r?.Status__c;
    redAccount.url =
      orgUrl +
      String.format(
        RED_ACCOUNT_PATH_FORMAT,
        new List<Object>{ row.RedAccount__c }
      );
    return redAccount;
  }

  private static String sortKey(User csm) {
    return String.join(
      new List<String>{ csm.Name, String.valueOf(csm.Id) },
      SORT_SEPARATOR
    );
  }

  private static String accountName(RedAccountComplianceAlert__c row) {
    if (String.isNotBlank(row.Account__r?.Name)) {
      return row.Account__r.Name;
    }
    if (String.isNotBlank(row.RedAccount__r?.Name)) {
      return row.RedAccount__r.Name;
    }
    return String.valueOf(row.RedAccount__c);
  }

  public class Delivery {
    public Notification notification;
    public List<RowAdvance> rowAdvances = new List<RowAdvance>();
    public Integer attempts = 0;
  }

  public class RowAdvance {
    public Id rowId;
    public Integer level;
    public Id csmId;
    public Id recipientId;

    public RowAdvance(Id rowId, Integer level, Id csmId, Id recipientId) {
      this.rowId = rowId;
      this.level = level;
      this.csmId = csmId;
      this.recipientId = recipientId;
    }
  }

  public class NotificationBatch {
    public String schemaVersion = SCHEMA_VERSION;
    public String runId;
    public List<Notification> notifications;

    public NotificationBatch(String runId, List<Notification> notifications) {
      this.runId = runId;
      this.notifications = notifications;
    }
  }

  public class Notification {
    public String schemaVersion = SCHEMA_VERSION;
    public String notificationType = NOTIFICATION_TYPE;
    public String recipientType;
    public Integer escalationLevel;
    public String idempotencyKey;
    public String alertDate;
    public Datetime sentAtUtc;
    public Person recipient;
    public Integer redAccountCount;
    public Card card;
  }

  public class Person {
    public String sfUserId;
    public String name;
    public String email;

    public Person(User person) {
      sfUserId = person.Id;
      name = person.Name;
      email = person.Email;
    }
  }

  public class Card {
    public String style;
    public String title;
    public String text;
    public String csmLabel;
    public String redAccountsLabel;
    public List<Section> sections = new List<Section>();
    public List<CardAction> actions = new List<CardAction>();
  }

  public class Section {
    public Integer escalationLevel;
    public String csmName;
    public String note;
    public Integer redAccountCount;
    public List<RedAccountLink> redAccounts = new List<RedAccountLink>();
    public List<String> redAccountLines = new List<String>();
    public Integer moreCount;
    public String moreText;
  }

  public class RedAccountLink {
    public String redAccountId;
    public String accountName;
    public String status;
    public String url;
  }

  public class CardAction {
    public String type;
    public String label;
    public String url;
  }
}
