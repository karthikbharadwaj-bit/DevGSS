public inherited sharing class RedAccountComplianceAlertGCPSender implements IRedAccountComplianceAlertSender {
  private static final Integer TIMEOUT_MS = 120000;
  private static final Integer MAX_ERROR_BODY_LENGTH = 200;
  private static final Integer HTTP_SUCCESS_MIN = 200;
  private static final Integer HTTP_SUCCESS_MAX_EXCLUSIVE = 300;
  private static final String METHOD_POST = 'POST';
  private static final String HEADER_CONTENT_TYPE = 'Content-Type';
  private static final String HEADER_AUTHORIZATION = 'Authorization';
  private static final String CONTENT_TYPE_JSON = 'application/json';
  private static final String BEARER_PREFIX = 'Bearer ';
  private static final String HTTP_ERROR_FORMAT = 'HTTP {0}: {1}';
  private static final String EXCEPTION_FORMAT = '{0}: {1}';
  private static final String MISSING_RESULTS_ERROR = 'GCP response has no results array';

  public RedAccountComplianceAlertSendResult send(
    RedAccountComplianceCardBuilder.NotificationBatch batch
  ) {
    RedAccountComplianceAlertSendResult result = new RedAccountComplianceAlertSendResult();
    try {
      HttpResponse response = new Http().send(buildRequest(batch));
      result.statusCode = response.getStatusCode();
      readResponse(response, result);
    } catch (Exception ex) {
      result.error = String.format(
        EXCEPTION_FORMAT,
        new List<Object>{ ex.getTypeName(), ex.getMessage() }
      );
    }
    return result;
  }

  private static HttpRequest buildRequest(
    RedAccountComplianceCardBuilder.NotificationBatch batch
  ) {
    GCPAuthUtil.GCPConfig config = GCPAuthUtil.loadConfig(
      GCPAuthUtil.RED_ACCOUNT_COMPLIANCE_ALERT
    );
    String idToken = GCPAuthUtil.exchangeJWTForIdentityToken(
      GCPAuthUtil.createSignedJWT(config),
      config.identityTokenUrl
    );
    HttpRequest request = new HttpRequest();
    request.setEndpoint(config.cloudRunEndpoint);
    request.setMethod(METHOD_POST);
    request.setHeader(HEADER_CONTENT_TYPE, CONTENT_TYPE_JSON);
    request.setHeader(HEADER_AUTHORIZATION, BEARER_PREFIX + idToken);
    request.setTimeout(TIMEOUT_MS);
    request.setBody(JSON.serialize(batch));
    return request;
  }

  private static void readResponse(
    HttpResponse response,
    RedAccountComplianceAlertSendResult result
  ) {
    String body = response.getBody();
    if (
      result.statusCode < HTTP_SUCCESS_MIN ||
      result.statusCode >= HTTP_SUCCESS_MAX_EXCLUSIVE
    ) {
      result.error = String.format(
        HTTP_ERROR_FORMAT,
        new List<Object>{
          result.statusCode,
          String.isBlank(body) ? '' : body.abbreviate(MAX_ERROR_BODY_LENGTH)
        }
      );
      return;
    }
    ResponseBody parsed = String.isBlank(body)
      ? null
      : (ResponseBody) JSON.deserialize(body, ResponseBody.class);
    if (parsed == null || parsed.results == null) {
      result.error = MISSING_RESULTS_ERROR;
      return;
    }
    for (RedAccountComplianceAlertSendResult.ItemResult item : parsed.results) {
      if (item != null && String.isNotBlank(item.idempotencyKey)) {
        result.keyToResult.put(item.idempotencyKey, item);
      }
    }
    result.isAccepted = true;
  }

  private class ResponseBody {
    public List<RedAccountComplianceAlertSendResult.ItemResult> results;
  }
}
