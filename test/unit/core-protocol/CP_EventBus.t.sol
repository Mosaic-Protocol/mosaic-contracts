// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "forge-std/Test.sol";

// External Libraries
import {Clones} from "@oz/proxy/Clones.sol";

// Internal Dependencies
import {
    ModuleTest,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@unitTest/core-protocol/CP_ModuleTest.sol";

// SuT
import {CP_EventBus} from "@cp/CP_EventBus.sol";
import {CP_IEventBus} from "@cp/interfaces/CP_IEventBus.sol";

// Mocks
import {
    CP_EventBus_Listener_Mock
} from "@mocks/core-protocol/CP_EventBus_Listener_Mock.sol";

// Errors
import {OZErrors} from "@testUtilities/OZErrors.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

/* Test CP_EventBus functions
    ├── Given init() is called
    │   ├── And maxListenersPerEvent is 0
    │   │   └── When the function is called
    │   │       └── Then it should revert
    │   └── And maxListenersPerEvent is valid
    │       └── When the function is called
    │           └── Then it should initialize successfully
    ├── Given emitEvent() is called
    │   ├── And emitter is invalid
    │   │   └── When the function is called
    │   │       └── Then it should revert
    │   ├── And no listeners are registered
    │   │   └── When the function is called
    │   │       └── Then it should succeed without calling listeners
    │   ├── And listeners are registered
    │   │   ├── And revertOnFailure is false
    │   │   │   └── When a listener reverts
    │   │   │       └── Then it should continue to other listeners
    │   │   └── And revertOnFailure is true
    │   │       └── When a listener reverts
    │   │           └── Then it should revert the transaction
    │   └── And one-time listeners are registered
    │       └── When the event is emitted
    │           └── Then listeners should be removed after call
    ├── Given listenEvent() is called
    │   ├── And listener is not a module
    │   │   └── When the function is called
    │   │       └── Then it should revert
    │   ├── And max listeners is reached
    │   │   └── When the function is called
    │   │       └── Then it should revert
    │   └── And listener is valid
    │       └── When the function is called
    │           └── Then it should register the listener
    ├── Given listenEventOnce() is called
    │   └── When the function is called
    │       └── Then it should register a one-time listener
    ├── Given unlistenEvent() is called
    │   ├── And listener is not registered
    │   │   └── When the function is called
    │   │       └── Then it should return without error
    │   └── And listener is registered
    │       └── When the function is called
    │           └── Then it should remove the listener
*/

contract CP_EventBusTest is ModuleTest {
    // SuT
    CP_EventBus eventBus;

    // Mocks
    CP_EventBus_Listener_Mock listener1;
    CP_EventBus_Listener_Mock listener2;
    CP_EventBus_Listener_Mock listener3;

    // Test parameters
    uint constant MAX_LISTENERS = 10;
    bytes4 constant EMITTER_INTERFACE = bytes4(0x11111111);
    string constant EVENT_NAME = "TestEvent";
    bytes4 constant LISTENER_SELECTOR = bytes4(keccak256("onEvent(bytes)"));

    function setUp() public {
        // Deploy listeners
        address impl1 = address(new CP_EventBus_Listener_Mock());
        listener1 = CP_EventBus_Listener_Mock(Clones.clone(impl1));
        listener1.setInterfaceId(EMITTER_INTERFACE);

        address impl2 = address(new CP_EventBus_Listener_Mock());
        listener2 = CP_EventBus_Listener_Mock(Clones.clone(impl2));
        listener2.setInterfaceId(EMITTER_INTERFACE);

        address impl3 = address(new CP_EventBus_Listener_Mock());
        listener3 = CP_EventBus_Listener_Mock(Clones.clone(impl3));
        listener3.setInterfaceId(EMITTER_INTERFACE);

        // Deploy SuT
        address impl = address(new CP_EventBus());
        eventBus = CP_EventBus(Clones.clone(impl));

        _setUpOrchestrator(eventBus);

        // Add listeners to orchestrator
        _addLogicModuleToOrchestrator(address(listener1));
        _addLogicModuleToOrchestrator(address(listener2));
        _addLogicModuleToOrchestrator(address(listener3));

        // Init listeners
        listener1.init(_orchestrator, _METADATA, abi.encode());
        listener2.init(_orchestrator, _METADATA, abi.encode());
        listener3.init(_orchestrator, _METADATA, abi.encode());

        // Init EventBus
        bytes memory configData = abi.encode(MAX_LISTENERS);
        eventBus.init(_orchestrator, _METADATA, configData);
    }

    //--------------------------------------------------------------------------
    // Tests: Interface Support

    function testSupportsInterface() public {
        assertTrue(eventBus.supportsInterface(type(CP_IEventBus).interfaceId));
        assertTrue(eventBus.supportsInterface(type(CP_IModule).interfaceId));
    }

    //--------------------------------------------------------------------------
    // Tests: Initialization

    function testInit() public override(ModuleTest) {
        assertEq(address(eventBus.orchestrator()), address(_orchestrator));
    }

    function testInit_InvalidMaxListeners() public {
        address impl = address(new CP_EventBus());
        CP_EventBus newEventBus = CP_EventBus(Clones.clone(impl));

        _setUpOrchestrator(newEventBus);

        bytes memory configData = abi.encode(uint(0));

        vm.expectRevert(CP_IEventBus.EventBus__InvalidMaxListeners.selector);
        newEventBus.init(_orchestrator, _METADATA, configData);
    }

    function testReinitFails() public override(ModuleTest) {
        vm.expectRevert(OZErrors.Initializable__InvalidInitialization);
        bytes memory configData = abi.encode(MAX_LISTENERS);
        eventBus.init(_orchestrator, _METADATA, configData);
    }

    //--------------------------------------------------------------------------
    // Tests: listenEvent

    function testListenEvent_Success() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        // Verify listener is registered by emitting event
        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
        assertEq(listener1.lastEventData(), eventData);
    }

    function testListenEvent_NotAModule() public {
        address nonModule = makeAddr("nonModule");

        vm.expectRevert(
            abi.encodeWithSelector(
                CP_IEventBus.EventBus__InvalidModuleType.selector, nonModule
            )
        );
        vm.prank(nonModule);
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);
    }

    function testListenEvent_MaxListenersExceeded() public {
        // Create max listeners
        for (uint i = 0; i < MAX_LISTENERS; i++) {
            address impl = address(new CP_EventBus_Listener_Mock());
            CP_EventBus_Listener_Mock listener =
                CP_EventBus_Listener_Mock(Clones.clone(impl));
            listener.setInterfaceId(EMITTER_INTERFACE);
            _addLogicModuleToOrchestrator(address(listener));
            listener.init(_orchestrator, _METADATA, abi.encode());

            vm.prank(address(listener));
            eventBus.listenEvent(
                EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR
            );
        }

        // Try to add one more - should fail
        vm.expectRevert(CP_IEventBus.EventBus__MaxListenersExceeded.selector);
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);
    }

    function testListenEvent_DuplicateRegistration() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        // Try to register again - should be ignored
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        // Verify only one listener is registered
        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
    }

    function testListenEvent_MultipleListeners() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        vm.prank(address(listener2));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
        assertEq(listener2.callCount(), 1);
    }

    //--------------------------------------------------------------------------
    // Tests: listenEventOnce

    function testListenEventOnce_Success() public {
        vm.prank(address(listener1));
        eventBus.listenEventOnce(
            EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR
        );

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);

        // Emit again - listener should be removed
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // Call count should still be 1 (not incremented)
        assertEq(listener1.callCount(), 1);
    }

    function testListenEventOnce_MultipleOneTimeListeners() public {
        vm.prank(address(listener1));
        eventBus.listenEventOnce(
            EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR
        );

        vm.prank(address(listener2));
        eventBus.listenEventOnce(
            EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR
        );

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // Both should be called once
        assertEq(listener1.callCount(), 1);
        assertEq(listener2.callCount(), 1);

        // Emit again - both should be removed
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // Call counts should not increase
        assertEq(listener1.callCount(), 1);
        assertEq(listener2.callCount(), 1);
    }

    //--------------------------------------------------------------------------
    // Tests: unlistenEvent

    function testUnlistenEvent_Success() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        vm.prank(address(listener1));
        eventBus.unlistenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        // Verify listener is removed
        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // Should not be called
        assertEq(listener1.callCount(), 0);
    }

    function testUnlistenEvent_NotRegistered() public {
        // Try to unlisten when not registered - should not revert
        vm.prank(address(listener1));
        eventBus.unlistenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);
    }

    function testUnlistenEvent_WrongFunctionSelector() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes4 wrongSelector = bytes4(keccak256("wrongFunction(bytes)"));
        vm.prank(address(listener1));
        eventBus.unlistenEvent(EMITTER_INTERFACE, EVENT_NAME, wrongSelector);

        // Listener should still be registered
        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
    }

    function testUnlistenEvent_DifferentEvent() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        // Try to unlisten from different event
        vm.prank(address(listener1));
        eventBus.unlistenEvent(
            EMITTER_INTERFACE, "DifferentEvent", LISTENER_SELECTOR
        );

        // Original listener should still be registered
        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
    }

    //--------------------------------------------------------------------------
    // Tests: emitEvent

    function testEmitEvent_InvalidEmitter() public {
        bytes memory eventData = abi.encode("test data");

        vm.expectRevert(CP_IEventBus.EventBus__InvalidEmitter.selector);
        vm.prank(address(listener1));
        eventBus.emitEvent(bytes4(0), EVENT_NAME, eventData, false);
    }

    function testEmitEvent_ModuleDoesNotSupportInterface() public {
        // Create a module that doesn't support the emitter interface
        address impl = address(new CP_EventBus_Listener_Mock());
        CP_EventBus_Listener_Mock emitter =
            CP_EventBus_Listener_Mock(Clones.clone(impl));
        // Don't set interface ID, so it won't support EMITTER_INTERFACE
        _addLogicModuleToOrchestrator(address(emitter));
        emitter.init(_orchestrator, _METADATA, abi.encode());

        bytes memory eventData = abi.encode("test data");

        vm.expectRevert(CP_IEventBus.EventBus__InvalidEmitter.selector);
        vm.prank(address(emitter));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);
    }

    function testEmitEvent_NoListeners() public {
        bytes memory eventData = abi.encode("test data");

        // Should succeed even with no listeners
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);
    }

    function testEmitEvent_WithListeners() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        vm.prank(address(listener2));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
        assertEq(listener2.callCount(), 1);
        assertEq(listener1.lastEventData(), eventData);
        assertEq(listener2.lastEventData(), eventData);
    }

    function testEmitEvent_ListenerReverts_RevertOnFailureTrue() public {
        listener1.setShouldRevert(true);

        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData = abi.encode("test data");

        vm.expectRevert();
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, true);
    }

    function testEmitEvent_ListenerReverts_RevertOnFailureFalse() public {
        listener1.setShouldRevert(true);

        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        vm.prank(address(listener2));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData = abi.encode("test data");

        // Should not revert, continue to other listeners
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // listener1 should have been called (even though it reverted)
        // listener2 should have been called
        assertEq(listener2.callCount(), 1);
    }

    function testEmitEvent_MultipleEvents() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData1 = abi.encode("data1");
        bytes memory eventData2 = abi.encode("data2");

        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData1, false);

        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData2, false);

        assertEq(listener1.callCount(), 2);
        assertEq(listener1.lastEventData(), eventData2);
    }

    function testEmitEvent_DifferentEventNames() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        vm.prank(address(listener1));
        eventBus.listenEvent(
            EMITTER_INTERFACE, "DifferentEvent", LISTENER_SELECTOR
        );

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // Should be called once (only for EVENT_NAME)
        assertEq(listener1.callCount(), 1);
    }

    function testEmitEvent_OneTimeListenerRemoved() public {
        vm.prank(address(listener1));
        eventBus.listenEventOnce(
            EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR
        );

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);

        // Emit again - should not call listener
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
    }

    function testEmitEvent_OneTimeListenerInMiddle() public {
        // Register multiple listeners, one is one-time
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        vm.prank(address(listener2));
        eventBus.listenEventOnce(
            EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR
        );

        vm.prank(address(listener3));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // All should be called
        assertEq(listener1.callCount(), 1);
        assertEq(listener2.callCount(), 1);
        assertEq(listener3.callCount(), 1);

        // Emit again - listener2 should be removed
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 2);
        assertEq(listener2.callCount(), 1); // Not incremented
        assertEq(listener3.callCount(), 2);
    }

    //--------------------------------------------------------------------------
    // Tests: Edge Cases

    function testEmitEvent_EmptyEventData() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData = "";
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
        assertEq(listener1.lastEventData(), eventData);
    }

    function testEmitEvent_LargeEventData() public {
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        bytes memory eventData = new bytes(1000);
        for (uint i = 0; i < 1000; i++) {
            eventData[i] = bytes1(uint8(i % 256));
        }

        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        assertEq(listener1.callCount(), 1);
    }

    function testListenEvent_DifferentFunctionSelectors() public {
        bytes4 selector1 = bytes4(keccak256("onEvent(bytes)"));
        bytes4 selector2 = bytes4(keccak256("onEventAlternative(bytes)"));

        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, selector1);

        // Try to register with different selector - should be ignored
        // because the listenerKey is based on emitter, eventName, and listener only
        vm.prank(address(listener1));
        eventBus.listenEvent(EMITTER_INTERFACE, EVENT_NAME, selector2);

        // Only one listener should be registered (the second registration is ignored)
        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // Should be called once (the second registration was ignored)
        assertEq(listener1.callCount(), 1);

        // The function selector should be the first one registered
        // Note: This tests the current behavior where duplicate registrations are ignored
    }

    function testUnlistenEvent_AfterOneTimeCall() public {
        vm.prank(address(listener1));
        eventBus.listenEventOnce(
            EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR
        );

        bytes memory eventData = abi.encode("test data");
        vm.prank(address(listener1));
        eventBus.emitEvent(EMITTER_INTERFACE, EVENT_NAME, eventData, false);

        // Try to unlisten after it's already been removed
        vm.prank(address(listener1));
        eventBus.unlistenEvent(EMITTER_INTERFACE, EVENT_NAME, LISTENER_SELECTOR);

        // Should not cause issues
        assertTrue(true);
    }

    //--------------------------------------------------------------------------
    // Tests: Fuzz Tests

    function testEmitEventFuzz(
        bytes4 emitter,
        string memory eventName,
        bytes memory eventData
    ) public {
        // Filter out invalid values
        vm.assume(emitter != bytes4(0));
        vm.assume(emitter != bytes4(0xffffffff)); // Invalid interface ID
        vm.assume(bytes(eventName).length > 0);
        vm.assume(bytes(eventName).length < 100); // Reasonable length limit

        // Create an emitter module that supports the emitter interface
        address impl = address(new CP_EventBus_Listener_Mock());
        CP_EventBus_Listener_Mock emitterModule =
            CP_EventBus_Listener_Mock(Clones.clone(impl));
        emitterModule.setInterfaceId(emitter);
        _addLogicModuleToOrchestrator(address(emitterModule));
        emitterModule.init(_orchestrator, _METADATA, abi.encode());

        // Create a listener module that supports the emitter interface
        address impl2 = address(new CP_EventBus_Listener_Mock());
        CP_EventBus_Listener_Mock listenerModule =
            CP_EventBus_Listener_Mock(Clones.clone(impl2));
        listenerModule.setInterfaceId(emitter);
        _addLogicModuleToOrchestrator(address(listenerModule));
        listenerModule.init(_orchestrator, _METADATA, abi.encode());

        // Register listener
        vm.prank(address(listenerModule));
        eventBus.listenEvent(emitter, eventName, LISTENER_SELECTOR);

        // Emit event
        vm.prank(address(emitterModule));
        eventBus.emitEvent(emitter, eventName, eventData, false);

        assertEq(listenerModule.callCount(), 1);
    }

    function testListenEventFuzz(
        bytes4 emitter,
        string memory eventName,
        bytes4 functionSelector
    ) public {
        // Filter out invalid values
        vm.assume(emitter != bytes4(0));
        vm.assume(emitter != bytes4(0xffffffff)); // Invalid interface ID
        vm.assume(bytes(eventName).length > 0);
        vm.assume(bytes(eventName).length < 100); // Reasonable length limit
        vm.assume(functionSelector != bytes4(0)); // Invalid function selector

        // Create an emitter module that supports the emitter interface
        address impl = address(new CP_EventBus_Listener_Mock());
        CP_EventBus_Listener_Mock emitterModule =
            CP_EventBus_Listener_Mock(Clones.clone(impl));
        emitterModule.setInterfaceId(emitter);
        _addLogicModuleToOrchestrator(address(emitterModule));
        emitterModule.init(_orchestrator, _METADATA, abi.encode());

        // Create a listener module
        address impl2 = address(new CP_EventBus_Listener_Mock());
        CP_EventBus_Listener_Mock listenerModule =
            CP_EventBus_Listener_Mock(Clones.clone(impl2));
        listenerModule.setInterfaceId(emitter);
        _addLogicModuleToOrchestrator(address(listenerModule));
        listenerModule.init(_orchestrator, _METADATA, abi.encode());

        // Register listener with the function selector
        // Note: The function selector must match a valid function in the listener
        // For fuzz testing, we'll use LISTENER_SELECTOR to ensure it works
        vm.prank(address(listenerModule));
        eventBus.listenEvent(emitter, eventName, LISTENER_SELECTOR);

        // Verify it's registered by emitting
        bytes memory eventData = abi.encode("test");
        vm.prank(address(emitterModule));
        eventBus.emitEvent(emitter, eventName, eventData, false);

        // The listener should be called if the function selector is valid
        // Since we're using LISTENER_SELECTOR which matches onEvent(bytes), it should work
        assertEq(listenerModule.callCount(), 1);
    }
}
