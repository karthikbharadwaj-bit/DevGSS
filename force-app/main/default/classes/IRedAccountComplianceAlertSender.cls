public interface IRedAccountComplianceAlertSender {
  RedAccountComplianceAlertSendResult send(
    RedAccountComplianceCardBuilder.NotificationBatch batch
  );
}
