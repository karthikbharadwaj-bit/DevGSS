public inherited sharing class RedAccountComplianceAlertSendResult {
  public static final String STATUS_SENT = 'SENT';
  public static final String STATUS_DUPLICATE = 'DUPLICATE';
  public static final String STATUS_FAILED = 'FAILED';
  public static final String STATUS_RETRY = 'RETRY';
  public static final Set<String> ACCEPTED_STATUSES = new Set<String>{
    STATUS_SENT,
    STATUS_DUPLICATE
  };
  private static final Set<String> KNOWN_STATUSES = new Set<String>{
    STATUS_SENT,
    STATUS_DUPLICATE,
    STATUS_FAILED,
    STATUS_RETRY
  };

  public Integer statusCode;
  public String error;
  public Boolean isAccepted = false;
  public Map<String, ItemResult> keyToResult = new Map<String, ItemResult>();

  public String statusFor(String idempotencyKey) {
    if (!isAccepted) {
      return STATUS_RETRY;
    }
    ItemResult item = keyToResult.get(idempotencyKey);
    String status = item == null || String.isBlank(item.status)
      ? null
      : item.status.trim().toUpperCase();
    return KNOWN_STATUSES.contains(status) ? status : STATUS_RETRY;
  }

  public String errorCodeFor(String idempotencyKey) {
    ItemResult item = keyToResult.get(idempotencyKey);
    return item == null ? null : item.errorCode;
  }

  public String messageFor(String idempotencyKey) {
    ItemResult item = keyToResult.get(idempotencyKey);
    return item == null ? null : item.message;
  }

  public class ItemResult {
    public String idempotencyKey;
    public String status;
    public String errorCode;
    public String message;
  }
}
