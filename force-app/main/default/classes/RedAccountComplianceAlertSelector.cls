/**
 * Every query of the Red Account Compliance Alert (LTR-3998). The alert rows use this selector's
 * own SObject type; the Red Account, User and AsyncApexJob queries use a QueryFactory on that type
 * so this feature adds nothing to the shared selectors.
 */
public inherited sharing class RedAccountComplianceAlertSelector extends SObjectSelector {
  private static final Set<String> ACTIVE_JOB_STATUSES = new Set<String>{
    'Holding',
    'Queued',
    'Preparing',
    'Processing'
  };

  public RedAccountComplianceAlertSelector() {
    super();
  }

  public RedAccountComplianceAlertSelector(
    Boolean enforceCRUD,
    Boolean enforceFLS
  ) {
    super(enforceCRUD, enforceFLS);
  }

  public override Schema.SObjectType getSObjectType() {
    return RedAccountComplianceAlert__c.SObjectType;
  }

  public override List<Schema.SObjectField> getDefaultFieldList() {
    return new List<Schema.SObjectField>{
      RedAccountComplianceAlert__c.Id,
      RedAccountComplianceAlert__c.RedAccount__c,
      RedAccountComplianceAlert__c.Account__c,
      RedAccountComplianceAlert__c.Csm__c,
      RedAccountComplianceAlert__c.UniqueKey__c,
      RedAccountComplianceAlert__c.OpenedDate__c,
      RedAccountComplianceAlert__c.AlertsSent__c,
      RedAccountComplianceAlert__c.LastAlertDate__c,
      RedAccountComplianceAlert__c.Step1SentDate__c,
      RedAccountComplianceAlert__c.Step2SentDate__c,
      RedAccountComplianceAlert__c.Step3SentDate__c,
      RedAccountComplianceAlert__c.Step3Recipient__c,
      RedAccountComplianceAlert__c.ClosedDate__c,
      RedAccountComplianceAlert__c.CloseReason__c
    };
  }

  /** Open rows, with what the sync needs to close them and the router and card need to send. */
  public QueryFactory selectOpen() {
    return newQueryFactory()
      .setFactoryName('selectOpenRedAccountComplianceAlerts')
      .selectFields(
        new List<String>{
          'Account__r.Name',
          'Csm__r.Name',
          'RedAccount__r.Name',
          'RedAccount__r.Status__c',
          'RedAccount__r.Related_Renewal_Opportunity__c',
          'RedAccount__r.Related_Case__c',
          'RedAccount__r.EscalatedAccount__r.CSM__c'
        }
      )
      .setCondition('ClosedDate__c = null');
  }

  public QueryFactory selectByUniqueKeys(Set<String> uniqueKeys) {
    return newQueryFactory()
      .setFactoryName('selectRedAccountComplianceAlertsByUniqueKeys')
      .withoutSelectorOrderByIncluded()
      .setCondition('UniqueKey__c IN :bind0')
      .setQueryBindings(new List<Object>{ uniqueKeys });
  }

  /** Closed rows of the given Red Accounts, newest first, so the first row seen per Red Account is its latest. */
  public QueryFactory selectClosedByRedAccountIds(Set<Id> redAccountIds) {
    return newQueryFactory()
      .setFactoryName('selectClosedRedAccountComplianceAlertsByRedAccountIds')
      .withoutSelectorOrderByIncluded()
      .setCondition('RedAccount__c IN :bind0 AND ClosedDate__c != null')
      .setQueryBindings(new List<Object>{ redAccountIds })
      .addOrdering(
        RedAccountComplianceAlert__c.ClosedDate__c,
        QueryFactory.SortOrder.DESCENDING
      )
      .addOrdering(
        RedAccountComplianceAlert__c.CreatedDate,
        QueryFactory.SortOrder.DESCENDING
      );
  }

  /**
   * Non-compliant Red Accounts: still red (no end date), a % status, and both link fields blank.
   * Carries the Account's CSM and the CSM's manager so the sync can tell whether anyone can be notified.
   */
  public QueryFactory selectNonCompliantRedAccounts(
    Set<String> percentStatuses
  ) {
    return new QueryFactory(Red_Account__c.SObjectType)
      .setFactoryName('selectNonCompliantRedAccounts')
      .withoutSelectorFieldsIncluded()
      .withoutSelectorOrderByIncluded()
      .selectFields(
        new List<Schema.SObjectField>{
          Red_Account__c.Id,
          Red_Account__c.Name,
          Red_Account__c.Status__c,
          Red_Account__c.EscalatedAccount__c
        }
      )
      .selectFields(
        new List<String>{
          'EscalatedAccount__r.Name',
          'EscalatedAccount__r.CSM__c',
          'EscalatedAccount__r.CSM__r.Name',
          'EscalatedAccount__r.CSM__r.Email',
          'EscalatedAccount__r.CSM__r.IsActive',
          'EscalatedAccount__r.CSM__r.ManagerId',
          'EscalatedAccount__r.CSM__r.Manager.Email',
          'EscalatedAccount__r.CSM__r.Manager.IsActive'
        }
      )
      .setCondition(
        'Red_End_Date__c = null AND Status__c IN :bind0' +
        ' AND Related_Renewal_Opportunity__c = null AND Related_Case__c = null'
      )
      .setQueryBindings(new List<Object>{ percentStatuses });
  }

  /** CSMs with their manager: the recipients of notifications 1 and 2, and of notification 3. */
  public QueryFactory selectUsersWithManagerByIds(Set<Id> userIds) {
    return new QueryFactory(User.SObjectType)
      .setFactoryName('selectRedAccountComplianceUsersWithManagerByIds')
      .withoutSelectorFieldsIncluded()
      .withoutSelectorOrderByIncluded()
      .selectFields(
        new List<Schema.SObjectField>{
          User.Id,
          User.Name,
          User.Email,
          User.IsActive,
          User.ManagerId
        }
      )
      .selectFields(
        new List<String>{
          'Manager.Id',
          'Manager.Name',
          'Manager.Email',
          'Manager.IsActive'
        }
      )
      .setCondition('Id IN :bind0')
      .setQueryBindings(new List<Object>{ userIds });
  }

  public QueryFactory selectActiveQueueableJobsByClassName(String className) {
    return new QueryFactory(AsyncApexJob.SObjectType)
      .setFactoryName('selectRedAccountComplianceActiveQueueableJobs')
      .withoutSelectorFieldsIncluded()
      .withoutSelectorOrderByIncluded()
      .selectFields(
        new List<Schema.SObjectField>{ AsyncApexJob.Id, AsyncApexJob.Status }
      )
      .setCondition(
        'ApexClass.Name = :bind0 AND JobType = \'Queueable\' AND Status IN :bind1'
      )
      .setQueryBindings(new List<Object>{ className, ACTIVE_JOB_STATUSES });
  }
}
