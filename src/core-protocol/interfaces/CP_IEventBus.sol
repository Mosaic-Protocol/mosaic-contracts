// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

interface CP_IEventBus is CP_IModule {
    //--------------------------------------------------------------------------
    // Errors

    /// @notice The emitter module has an invalid interface ID.
    error EventBus__InvalidEmitter();

    /// @notice Maximum number of listeners per event has been exceeded.
    error EventBus__MaxListenersExceeded();

    /// @notice The given address is not a module.
    error EventBus__InvalidModuleType(address module);

    /// @notice Invalid max listeners per event configuration.
    error EventBus__InvalidMaxListeners();

    //--------------------------------------------------------------------------
    // Functions

    /// @notice Emits an event and notifies all registered listeners.
    /// @dev Only callable by modules registered in the orchestrator.
    /// @param emitter The interface ID of the emitter module.
    /// @param eventName The name of the event.
    /// @param eventData The encoded event data.
    /// @param revertOnFailure If true, reverts the transaction if any listener call fails. If false, continues to other listeners.
    function emitEvent(
        bytes4 emitter,
        string calldata eventName,
        bytes calldata eventData,
        bool revertOnFailure
    ) external;

    /// @notice Registers a listener for an event.
    /// @dev Only callable by modules registered in the orchestrator.
    /// @param emitter The interface ID of the emitter module.
    /// @param eventName The name of the event.
    /// @param listenerFunctionSelector The function selector of the listener function.
    function listenEvent(
        bytes4 emitter,
        string calldata eventName,
        bytes4 listenerFunctionSelector
    ) external;

    /// @notice Registers a listener for an event that will be removed after first call.
    /// @dev Only callable by modules registered in the orchestrator.
    /// @param emitter The interface ID of the emitter module.
    /// @param eventName The name of the event.
    /// @param listenerFunctionSelector The function selector of the listener function.
    function listenEventOnce(
        bytes4 emitter,
        string calldata eventName,
        bytes4 listenerFunctionSelector
    ) external;

    /// @notice Unregisters a listener from an event.
    /// @dev Only callable by the listener module itself.
    /// @param emitter The interface ID of the emitter module.
    /// @param eventName The name of the event.
    /// @param listenerFunctionSelector The function selector of the listener function.
    function unlistenEvent(
        bytes4 emitter,
        string calldata eventName,
        bytes4 listenerFunctionSelector
    ) external;
}
