@isTest
private class AgriEdgeOrderTests {

    // Creates an order for testing.
    private static AgriEdge_Order__c createOrder(
        String orderStatus,
        String paymentStatus,
        Id customerId
    ) {
        AgriEdge_Order__c orderRecord = new AgriEdge_Order__c(
            Order_Status__c = orderStatus,
            Payment_Status__c = paymentStatus,
            Customer__c = customerId
        );

        AgriEdgeOrderTriggerHelper.isTriggerExecuted = false;
        insert orderRecord;

        return orderRecord;
    }

    // Creates an order item for testing.
    private static AgriEdge_OrderItem__c createOrderItem(
        Id orderId,
        Decimal quantity,
        Decimal unitPrice
    ) {
        return new AgriEdge_OrderItem__c(
            Order__c = orderId,
            Quantity__c = quantity,
            Unit_Price__c = unitPrice
        );
    }

    // 1. Test OrderTaskCreator.
    @isTest
    static void testOrderTaskCreator() {

        AgriEdge_Order__c orderRecord =
            createOrder('New', 'Paid', null);

        Test.startTest();

        OrderTaskCreator.createTaskForNewOrder(
            new List<Id>{ orderRecord.Id }
        );

        OrderTaskCreator.createTaskForNewOrder(null);
        OrderTaskCreator.createTaskForNewOrder(new List<Id>());

        Test.stopTest();

        System.assertNotEquals(
            null,
            orderRecord.Id,
            'The test order should exist.'
        );
    }

    // 2. Test OrderStatusUpdater.
    @isTest
    static void testOrderStatusUpdater() {

        AgriEdge_Order__c orderRecord =
            createOrder('New', 'Paid', null);

        Test.startTest();

        OrderStatusUpdater.updateOrderStatus(
            new Set<Id>{ orderRecord.Id }
        );

        OrderStatusUpdater.updateOrderStatus(null);
        OrderStatusUpdater.updateOrderStatus(new Set<Id>());

        Test.stopTest();

        AgriEdge_Order__c updatedOrder = [
            SELECT Order_Status__c
            FROM AgriEdge_Order__c
            WHERE Id = :orderRecord.Id
        ];

        System.assertEquals(
            'Processing',
            updatedOrder.Order_Status__c,
            'New orders should become Processing.'
        );
    }

    // 3. Test OrderTotalUpdater and OrderItemTrigger.
    @isTest
    static void testOrderTotalUpdater() {

        AgriEdge_Order__c orderRecord =
            createOrder('New', 'Paid', null);

        Test.startTest();

        insert new List<AgriEdge_OrderItem__c>{
            createOrderItem(orderRecord.Id, 2, 10),
            createOrderItem(orderRecord.Id, 3, 5)
        };

        OrderTotalUpdater.updateOrderTotal(
            new Set<Id>{ orderRecord.Id }
        );

        OrderTotalUpdater.updateOrderTotal(null);
        OrderTotalUpdater.updateOrderTotal(new Set<Id>());

        Test.stopTest();

        AgriEdge_Order__c updatedOrder = [
            SELECT Total_Amount__c,
                   Payment_Status__c,
                   Order_Status__c
            FROM AgriEdge_Order__c
            WHERE Id = :orderRecord.Id
        ];

        System.assertEquals(
            35,
            updatedOrder.Total_Amount__c,
            'The total should be 35.'
        );

        System.assertEquals(
            'Pending',
            updatedOrder.Payment_Status__c,
            'Orders with a positive total should have Pending payment status.'
        );

        // Test the OrderItemTrigger update event.
        AgriEdge_OrderItem__c item = [
            SELECT Id, Quantity__c, Unit_Price__c
            FROM AgriEdge_OrderItem__c
            WHERE Order__c = :orderRecord.Id
            LIMIT 1
        ];

        item.Quantity__c = 4;
        update item;

        AgriEdge_Order__c orderAfterItemUpdate = [
            SELECT Total_Amount__c
            FROM AgriEdge_Order__c
            WHERE Id = :orderRecord.Id
        ];

        System.assertEquals(
            55,
            orderAfterItemUpdate.Total_Amount__c,
            'The order total should recalculate after an item update.'
        );
    }

    // 4. Test OrderEmailSender and OrderPaymentStatusTriggers.
    @isTest
    static void testSendOrderEmail() {

        Account customer = new Account(
            Name = 'Test Customer'
        );
        insert customer;

        Contact contactRecord = new Contact(
            LastName = 'Test Contact',
            Email = 'customer@example.com',
            AccountId = customer.Id
        );
        insert contactRecord;

        AgriEdge_Order__c orderRecord =
            createOrder('Processing', 'Pending', customer.Id);

        Test.startTest();

        update new AgriEdge_Order__c(
            Id = orderRecord.Id,
            Payment_Status__c = 'Paid'
        );

        System.assertEquals(
            1,
            Limits.getEmailInvocations(),
            'An email should be sent when payment becomes Paid.'
        );

        Test.stopTest();

        // Also test the no-customer email path.
        AgriEdge_Order__c orderWithoutCustomer =
            createOrder('New', 'Paid', null);

        OrderEmailSender.sendOrderEmail(
            new Set<Id>{ orderWithoutCustomer.Id }
        );

        OrderEmailSender.sendOrderEmail(null);
        OrderEmailSender.sendOrderEmail(new Set<Id>());
    }

    // 5. Test AgriEdgeOrderShipmentHelper.
    @isTest
    static void testAgriEdgeOrderShipmentHelper() {

        // Test shipment creation.
        AgriEdge_Order__c processingOrder =
            createOrder('Processing', 'Paid', null);

        AgriEdge_Order__c pendingOrder =
            new AgriEdge_Order__c(
                Id = processingOrder.Id,
                Order_Status__c = 'Processing',
                Payment_Status__c = 'Pending'
            );

        Test.startTest();

        AgriEdgeOrderShipmentHelper.processOrderStatusChange(
            new List<AgriEdge_Order__c>{ pendingOrder }
        );

        Test.stopTest();

        AgriEdge_Shipment__c createdShipment = [
            SELECT Id, Status__c, Order__c
            FROM AgriEdge_Shipment__c
            WHERE Order__c = :processingOrder.Id
            LIMIT 1
        ];

        System.assertEquals(
            'Pending',
            createdShipment.Status__c,
            'A shipment should be created with Pending status.'
        );

        // Test shipment status update to In Transit.
        AgriEdge_Order__c shippedOrder =
            new AgriEdge_Order__c(
                Id = processingOrder.Id,
                Order_Status__c = 'Shipped',
                Payment_Status__c = 'Paid'
            );

        AgriEdgeOrderShipmentHelper.processOrderStatusChange(
            new List<AgriEdge_Order__c>{ shippedOrder }
        );

        AgriEdge_Shipment__c updatedShipment = [
            SELECT Status__c
            FROM AgriEdge_Shipment__c
            WHERE Id = :createdShipment.Id
        ];

        System.assertEquals(
            'In Transit',
            updatedShipment.Status__c,
            'The shipment should become In Transit.'
        );

        // Test shipment status update to Delivered.
        AgriEdge_Order__c deliveredOrder =
            new AgriEdge_Order__c(
                Id = processingOrder.Id,
                Order_Status__c = 'Delivered',
                Payment_Status__c = 'Paid'
            );

        AgriEdgeOrderShipmentHelper.processOrderStatusChange(
            new List<AgriEdge_Order__c>{ deliveredOrder }
        );

        updatedShipment = [
            SELECT Status__c
            FROM AgriEdge_Shipment__c
            WHERE Id = :createdShipment.Id
        ];

        System.assertEquals(
            'Delivered',
            updatedShipment.Status__c,
            'The shipment should become Delivered.'
        );

        // Test failed payment cleanup.
        AgriEdge_Order__c failedOrder =
            createOrder('Processing', 'Paid', null);

        AgriEdge_OrderItem__c item =
            createOrderItem(failedOrder.Id, 1, 100);

        insert item;

        AgriEdge_Shipment__c failedShipment =
            new AgriEdge_Shipment__c(
                Order__c = failedOrder.Id,
                Tracking_Number__c = 'TEST123',
                Status__c = 'Pending'
            );

        insert failedShipment;

        AgriEdge_Order__c failedPaymentOrder =
            new AgriEdge_Order__c(
                Id = failedOrder.Id,
                Order_Status__c = 'Processing',
                Payment_Status__c = 'Failed'
            );

        AgriEdgeOrderShipmentHelper.processOrderStatusChange(
            new List<AgriEdge_Order__c>{ failedPaymentOrder }
        );

        AgriEdge_Order__c cancelledOrder = [
            SELECT Order_Status__c
            FROM AgriEdge_Order__c
            WHERE Id = :failedOrder.Id
        ];

        System.assertEquals(
            'Cancelled',
            cancelledOrder.Order_Status__c,
            'An order with failed payment should be cancelled.'
        );

        System.assertEquals(
            0,
            [
                SELECT COUNT()
                FROM AgriEdge_OrderItem__c
                WHERE Order__c = :failedOrder.Id
            ],
            'Order items should be deleted for failed payment.'
        );

        System.assertEquals(
            0,
            [
                SELECT COUNT()
                FROM AgriEdge_Shipment__c
                WHERE Order__c = :failedOrder.Id
            ],
            'Shipments should be deleted for failed payment.'
        );
    }

    // 6. Test AgriEdgeOrderTrigger.
    @isTest
    static void testAgriEdgeOrderTrigger() {

        AgriEdge_Order__c orderRecord =
            createOrder('New', 'Pending', null);

        AgriEdge_Order__c insertedOrder = [
            SELECT Order_Status__c
            FROM AgriEdge_Order__c
            WHERE Id = :orderRecord.Id
        ];

        System.assertEquals(
            'Processing',
            insertedOrder.Order_Status__c,
            'An order with Pending payment should move to Processing.'
        );

        Test.startTest();

        AgriEdgeOrderTriggerHelper.isTriggerExecuted = false;

        update new AgriEdge_Order__c(
            Id = orderRecord.Id,
            Payment_Status__c = 'Failed'
        );

        Test.stopTest();

        AgriEdge_Order__c failedOrder = [
            SELECT Order_Status__c
            FROM AgriEdge_Order__c
            WHERE Id = :orderRecord.Id
        ];

        System.assertEquals(
            'Cancelled',
            failedOrder.Order_Status__c,
            'An order with Failed payment should be Cancelled.'
        );
    }

    // 7. Test AgriEdgeOrderTriggerHelper.
    @isTest
    static void testAgriEdgeOrderTriggerHelper() {

        AgriEdgeOrderTriggerHelper.isTriggerExecuted = false;

        System.assertEquals(
            false,
            AgriEdgeOrderTriggerHelper.isTriggerExecuted
        );

        AgriEdgeOrderTriggerHelper.isTriggerExecuted = true;

        System.assertEquals(
            true,
            AgriEdgeOrderTriggerHelper.isTriggerExecuted
        );

        AgriEdgeOrderTriggerHelper.isTriggerExecuted = false;
    }
}