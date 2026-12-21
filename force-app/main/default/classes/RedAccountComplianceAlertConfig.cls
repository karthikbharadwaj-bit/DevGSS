public inherited sharing class RedAccountComplianceAlertConfig {
  @TestVisible
  private static final Set<String> DEFAULT_PERCENT_STATUSES = new Set<String>{
    'Cancel 90% - Confirmed Intent',
    'Cancel 75% - High Risk',
    'Cancel 50% - Medium Risk',
    'Cancel 25% - Low Risk',
    'Downgrade 90% - Confirmed Intent',
    'Downgrade 75% - High Risk',
    'Downgrade 50% - Medium Risk',
    'Downgrade 25% - Low Risk'
  };
  @TestVisible
  private static final String DEFAULT_BUSINESS_HOURS_NAME = 'Default';
  @TestVisible
  private static final Integer DEFAULT_INTERVAL_BUSINESS_DAYS = 2;
  @TestVisible
  private static final Integer DEFAULT_BATCH_SIZE = 10;
  @TestVisible
  private static final Integer DEFAULT_BATCH_GAP_MINUTES = 2;
  @TestVisible
  private static final Integer DEFAULT_MAX_SEND_ATTEMPTS = 3;
  @TestVisible
  private static final Integer DEFAULT_MAX_LISTED_ACCOUNTS = 10;
  @TestVisible
  private static final Integer DEFAULT_FAILURE_ALERT_THRESHOLD = 5;
  @TestVisible
  private static final Integer MAX_NOTIFICATIONS_PER_REQUEST = 200;
  @TestVisible
  private static final Integer MAX_BATCH_GAP_MINUTES = 10;
  @TestVisible
  private static final Integer MAX_SEND_ATTEMPTS = 5;
  @TestVisible
  private static final Integer MAX_INTERVAL_BUSINESS_DAYS = 30;
  private static final Integer MIN_POSITIVE = 1;
  private static final Integer MIN_NON_NEGATIVE = 0;
  private static final String LIST_SEPARATOR = ',';
  private static final String INVALID_SETTING_FORMAT = '{0}.{1} has an invalid value: {2}';

  public Boolean isEnabled { get; private set; }
  public Boolean isDryRun { get; private set; }
  public Set<String> percentStatuses { get; private set; }
  public String businessHoursName { get; private set; }
  public Integer intervalBusinessDays { get; private set; }
  public Integer batchSize { get; private set; }
  public Integer batchGapMinutes { get; private set; }
  public Integer maxSendAttempts { get; private set; }
  public Integer maxListedAccounts { get; private set; }
  public Integer failureAlertThreshold { get; private set; }

  public static RedAccountComplianceAlertConfig load() {
    return new RedAccountComplianceAlertConfig(
      RedAccountComplianceAlertSettings__c.getOrgDefaults()
    );
  }

  public RedAccountComplianceAlertConfig(
    RedAccountComplianceAlertSettings__c settings
  ) {
    isEnabled = settings.IsEnabled__c == true;
    isDryRun = settings.IsDryRun__c != false;
    percentStatuses = splitList(settings.PercentStatuses__c);
    if (percentStatuses.isEmpty()) {
      percentStatuses.addAll(DEFAULT_PERCENT_STATUSES);
    }
    businessHoursName = String.isBlank(settings.BusinessHoursName__c)
      ? DEFAULT_BUSINESS_HOURS_NAME
      : settings.BusinessHoursName__c.trim();
    intervalBusinessDays = integerOrDefault(
      settings.IntervalBusinessDays__c,
      DEFAULT_INTERVAL_BUSINESS_DAYS
    );
    batchSize = integerOrDefault(settings.BatchSize__c, DEFAULT_BATCH_SIZE);
    batchGapMinutes = integerOrDefault(
      settings.BatchGapMinutes__c,
      DEFAULT_BATCH_GAP_MINUTES
    );
    maxSendAttempts = integerOrDefault(
      settings.MaxSendAttempts__c,
      DEFAULT_MAX_SEND_ATTEMPTS
    );
    maxListedAccounts = integerOrDefault(
      settings.MaxAccountsPerCard__c,
      DEFAULT_MAX_LISTED_ACCOUNTS
    );
    failureAlertThreshold = integerOrDefault(
      settings.FailureAlertThreshold__c,
      DEFAULT_FAILURE_ALERT_THRESHOLD
    );
  }

  public void validate() {
    requireBetween(
      RedAccountComplianceAlertSettings__c.IntervalBusinessDays__c,
      intervalBusinessDays,
      MIN_POSITIVE,
      MAX_INTERVAL_BUSINESS_DAYS
    );
    requireBetween(
      RedAccountComplianceAlertSettings__c.BatchSize__c,
      batchSize,
      MIN_POSITIVE,
      MAX_NOTIFICATIONS_PER_REQUEST
    );
    requireBetween(
      RedAccountComplianceAlertSettings__c.BatchGapMinutes__c,
      batchGapMinutes,
      MIN_NON_NEGATIVE,
      MAX_BATCH_GAP_MINUTES
    );
    requireBetween(
      RedAccountComplianceAlertSettings__c.MaxSendAttempts__c,
      maxSendAttempts,
      MIN_POSITIVE,
      MAX_SEND_ATTEMPTS
    );
    requireBetween(
      RedAccountComplianceAlertSettings__c.MaxAccountsPerCard__c,
      maxListedAccounts,
      MIN_POSITIVE,
      null
    );
    requireBetween(
      RedAccountComplianceAlertSettings__c.FailureAlertThreshold__c,
      failureAlertThreshold,
      MIN_POSITIVE,
      null
    );
  }

  private static void requireBetween(
    Schema.SObjectField field,
    Integer value,
    Integer minimum,
    Integer maximum
  ) {
    if (value < minimum || (maximum != null && value > maximum)) {
      throw new ConfigException(
        String.format(
          INVALID_SETTING_FORMAT,
          new List<Object>{
            String.valueOf(RedAccountComplianceAlertSettings__c.SObjectType),
            String.valueOf(field),
            String.valueOf(value)
          }
        )
      );
    }
  }

  private static Integer integerOrDefault(Decimal value, Integer defaultValue) {
    return value == null ? defaultValue : value.intValue();
  }

  private static Set<String> splitList(String value) {
    Set<String> items = new Set<String>();
    if (String.isBlank(value)) {
      return items;
    }
    for (String item : value.split(LIST_SEPARATOR)) {
      if (String.isNotBlank(item)) {
        items.add(item.trim());
      }
    }
    return items;
  }

  public class ConfigException extends Exception {
  }
}
