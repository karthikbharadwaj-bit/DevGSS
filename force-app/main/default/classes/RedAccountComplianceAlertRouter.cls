/**
 * Decides, for each open row, whether a notification is due today and who gets it:
 * notification 1 and 2 to the Account's CSM, notification 3 to the CSM's manager, each at least
 * IntervalBusinessDays__c working days after the previous one. After notification 3 the row is left open
 * and gets nothing more.
 */
public inherited sharing class RedAccountComplianceAlertRouter {
  public static final Integer LEVEL_FIRST = 1;
  public static final Integer LEVEL_SECOND = 2;
  public static final Integer LEVEL_MANAGER = 3;
  private static final String UNREACHABLE_FORMAT = '{0}: {1}';
  private static final Date KNOWN_SUNDAY = Date.newInstance(1900, 1, 7);
  private static final Integer DAYS_PER_WEEK = 7;
  private static final Integer SUNDAY = 0;
  private static final Integer SATURDAY = 6;
  private static final Integer MAX_DAYS_SCANNED = 366;

  public final List<Route> routes = new List<Route>();
  public final List<RedAccountComplianceAlert__c> closedRows = new List<RedAccountComplianceAlert__c>();
  public final Map<String, Integer> unreachableToRowCount = new Map<String, Integer>();
  public Integer notDueCount { get; private set; }

  private final Date today;
  private final Id businessHoursId;
  private final Integer intervalBusinessDays;
  private final Map<Date, Date> lastAlertToDueDate = new Map<Date, Date>();

  /**
   * @param businessHoursId holidays come from this calendar; weekends never count. Null means Monday to Friday.
   */
  public RedAccountComplianceAlertRouter(
    Date today,
    Id businessHoursId,
    Integer intervalBusinessDays
  ) {
    this.today = today;
    this.businessHoursId = businessHoursId;
    this.intervalBusinessDays = intervalBusinessDays;
    notDueCount = 0;
  }

  public static Boolean isReachable(User recipient) {
    return recipient != null &&
      recipient.IsActive == true &&
      String.isNotBlank(recipient.Email);
  }

  /** The Account's current CSM; the CSM stored on the row only when the Red Account was not loaded. */
  public static Id csmIdOf(RedAccountComplianceAlert__c row) {
    return row.RedAccount__r == null
      ? row.Csm__c
      : row.RedAccount__r.EscalatedAccount__r?.CSM__c;
  }

  public void route(
    List<RedAccountComplianceAlert__c> openRows,
    Map<Id, User> csms
  ) {
    for (RedAccountComplianceAlert__c row : openRows) {
      if (alertsSent(row) >= LEVEL_MANAGER) {
        continue;
      }
      if (!isDue(row.LastAlertDate__c)) {
        notDueCount++;
        continue;
      }
      routeRow(row, csms.get(csmIdOf(row)));
    }
  }

  private void routeRow(RedAccountComplianceAlert__c row, User csm) {
    if (!isReachable(csm)) {
      // DECISION PENDING (LTR-3998): no CSM, or CSM inactive. Default: close as NO_CSM and log
      // NO_RECIPIENT. The alternative under discussion is to go straight to the CSM's manager.
      close(
        row,
        RedAccountComplianceAlertSync.REASON_NO_CSM,
        csm == null ? String.valueOf(csmIdOf(row)) : csm.Name
      );
      return;
    }
    Integer alertsSent = alertsSent(row);
    if (alertsSent < LEVEL_SECOND) {
      routes.add(new Route(row, csm, csm, alertsSent + 1));
      return;
    }
    if (!isReachable(csm.Manager)) {
      // DECISION PENDING (LTR-3998): manager missing or inactive at notification 3. Default: close as
      // NO_MANAGER and log NO_RECIPIENT. The alternative under discussion is the manager's manager.
      close(row, RedAccountComplianceAlertSync.REASON_NO_MANAGER, csm.Name);
      return;
    }
    routes.add(new Route(row, csm, csm.Manager, LEVEL_MANAGER));
  }

  @TestVisible
  private Boolean isDue(Date lastAlertDate) {
    if (lastAlertDate == null) {
      return true;
    }
    if (lastAlertDate >= today) {
      return false;
    }
    if (!lastAlertToDueDate.containsKey(lastAlertDate)) {
      lastAlertToDueDate.put(lastAlertDate, dueDate(lastAlertDate));
    }
    return lastAlertToDueDate.get(lastAlertDate) <= today;
  }

  /** The day on which intervalBusinessDays working days have passed since the last notification. */
  private Date dueDate(Date lastAlertDate) {
    Date day = lastAlertDate;
    Integer workingDays = 0;
    for (
      Integer scanned = 0;
      scanned < MAX_DAYS_SCANNED &&
      workingDays < intervalBusinessDays;
      scanned++
    ) {
      day = day.addDays(1);
      if (isWorkingDay(day)) {
        workingDays++;
      }
    }
    return day;
  }

  /** Monday to Friday, and not a holiday in the Business Hours (the same rule as GlipRuleEngine). */
  public Boolean isWorkingDay(Date day) {
    Integer weekday = Math.mod(KNOWN_SUNDAY.daysBetween(day), DAYS_PER_WEEK);
    if (weekday == SUNDAY || weekday == SATURDAY) {
      return false;
    }
    if (businessHoursId == null) {
      return true;
    }
    Datetime nextStart = BusinessHours.nextStartDate(
      businessHoursId,
      Datetime.newInstance(day, Time.newInstance(0, 0, 0, 0))
    );
    return nextStart == null || nextStart.date() == day;
  }

  private void close(
    RedAccountComplianceAlert__c row,
    String reason,
    String who
  ) {
    closedRows.add(
      new RedAccountComplianceAlert__c(
        Id = row.Id,
        ClosedDate__c = today,
        CloseReason__c = reason
      )
    );
    String unreachable = String.format(
      UNREACHABLE_FORMAT,
      new List<Object>{ reason, who }
    );
    Integer known = unreachableToRowCount.get(unreachable);
    unreachableToRowCount.put(unreachable, known == null ? 1 : known + 1);
  }

  private static Integer alertsSent(RedAccountComplianceAlert__c row) {
    return row.AlertsSent__c == null ? 0 : row.AlertsSent__c.intValue();
  }

  public class Route {
    public final RedAccountComplianceAlert__c row;
    public final User csm;
    public final User recipient;
    public final Integer level;

    public Route(
      RedAccountComplianceAlert__c row,
      User csm,
      User recipient,
      Integer level
    ) {
      this.row = row;
      this.csm = csm;
      this.recipient = recipient;
      this.level = level;
    }
  }
}
