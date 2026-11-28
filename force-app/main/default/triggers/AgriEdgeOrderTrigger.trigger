trigger AgriEdgeOrderTrigger on AgriEdge_Order__c (after insert, after update) {

    if (AgriEdgeOrderTriggerHelper.isTriggerExecuted) {
        return;
    }

    AgriEdgeOrderTriggerHelper.isTriggerExecuted = true;

    List<AgriEdge_Order__c> relevantOrders =
        new List<AgriEdge_Order__c>();

    List<AgriEdge_Order__c> ordersToUpdate =
        new List<AgriEdge_Order__c>();

    List<Id> failedOrderIds = new List<Id>();

    for (AgriEdge_Order__c order : Trigger.new) {

        AgriEdge_Order__c oldOrder = null;

        if (Trigger.isUpdate) {
            oldOrder = Trigger.oldMap.get(order.Id);
        }

        Boolean paymentStatusChanged =
            (oldOrder == null ||
             order.Payment_Status__c != oldOrder.Payment_Status__c);

        Boolean orderStatusChanged =
            (oldOrder == null ||
             order.Order_Status__c != oldOrder.Order_Status__c);

        if (Trigger.isInsert ||
            paymentStatusChanged ||
            orderStatusChanged) {

            relevantOrders.add(order);
        }

        if (order.Payment_Status__c == 'Pending' &&
            order.Order_Status__c != 'Processing') {

            ordersToUpdate.add(
                new AgriEdge_Order__c(
                    Id = order.Id,
                    Order_Status__c = 'Processing'
                )
            );
        }

        if (order.Payment_Status__c == 'Failed') {

            ordersToUpdate.add(
                new AgriEdge_Order__c(
                    Id = order.Id,
                    Order_Status__c = 'Cancelled'
                )
            );

            failedOrderIds.add(order.Id);
        }
    }

    if (!ordersToUpdate.isEmpty()) {
        update ordersToUpdate;
    }

    if (!failedOrderIds.isEmpty()) {

        List<AgriEdge_OrderItem__c> orderItemsToDelete = [
            SELECT Id
            FROM AgriEdge_OrderItem__c
            WHERE Order__c IN :failedOrderIds
        ];

        List<AgriEdge_Shipment__c> shipmentsToDelete = [
            SELECT Id
            FROM AgriEdge_Shipment__c
            WHERE Order__c IN :failedOrderIds
        ];

        if (!orderItemsToDelete.isEmpty()) {
            delete orderItemsToDelete;
        }

        if (!shipmentsToDelete.isEmpty()) {
            delete shipmentsToDelete;
        }
    }
}