// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {CP_IEventBus} from "@cp/interfaces/CP_IEventBus.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";
import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

// External Dependencies
import {IERC165} from "forge-std/interfaces/IERC165.sol";

/**
 * @title   Mosaic Event Bus
 *
 * @dev     This Contract provides an event bus system for modules within a Mosaic
 *          workflow. It allows modules to emit events and register listeners for
 *          events from other modules.
 *
 *          Events are identified by the combination of emitter interface ID and
 *          event name. Each listener can register a function to be called when
 *          the event is emitted.
 *
 * @custom:security-contact security@mosaic.build
 *                          In case of any concerns or findings, please refer to our Security Policy
 *                          at mosaic.build/security or email us directly!
 *
 * @author  Mosaic
 */
contract CP_EventBus is CP_Module, CP_IEventBus {
    /// @inheritdoc CP_Module
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(CP_IEventBus).interfaceId
            || super.supportsInterface(interfaceId);
    }

    //--------------------------------------------------------------------------
    // Storage

    /// @dev Maximum number of listeners allowed per event to avoid out-of-gas risk.
    uint private _maxListenersPerEvent;

    /// @dev Mapping from event key (keccak256(emitter, eventName)) to array of listener addresses
    mapping(bytes32 => address[]) private _listenersByEvent;

    /// @dev Mapping from listener key (keccak256(emitter, eventName, listener)) to function selector
    mapping(bytes32 => bytes4) private _functionSelectorByListener;

    /// @dev Mapping from listener key (keccak256(emitter, eventName, listener)) to isOneTime flag
    mapping(bytes32 => bool) private _isOneTimeByListener;

    /// @dev Mapping from listener key (keccak256(emitter, eventName, listener)) to event key for verification
    mapping(bytes32 => bytes32) private _eventKeyByListener;

    /// @dev Storage gap for future upgrades.
    uint[50] private __gap;

    //--------------------------------------------------------------------------
    // Modifiers

    /// @dev Checks that the caller is a module registered in the orchestrator.
    modifier onlyModule() {
        if (!orchestrator().isModule(msg.sender)) {
            revert EventBus__InvalidModuleType(msg.sender);
        }
        _;
    }

    //--------------------------------------------------------------------------
    // Initializer

    /// @inheritdoc CP_Module
    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory configData
    ) external override(CP_IModule, CP_Module) initializer {
        __Module_init(orchestrator_, metadata);

        // Decode configData to get maxListenersPerEvent
        uint maxListenersPerEvent = abi.decode(configData, (uint));
        if (maxListenersPerEvent == 0) {
            revert EventBus__InvalidMaxListeners();
        }
        _maxListenersPerEvent = maxListenersPerEvent;
    }

    //--------------------------------------------------------------------------
    // IEventBus_v1 Functions

    /// @inheritdoc CP_IEventBus
    function emitEvent(
        bytes4 emitter,
        string calldata eventName,
        bytes calldata eventData,
        bool revertOnFailure
    ) external onlyModule {
        if (
            emitter == bytes4(0)
                || !IERC165(msg.sender).supportsInterface(emitter)
        ) {
            revert EventBus__InvalidEmitter();
        }

        // Create event key from emitter interfaceId and event name
        bytes32 eventKey = keccak256(abi.encodePacked(emitter, eventName));

        // Get all listeners for this event
        address[] storage listeners = _listenersByEvent[eventKey];

        // Call each listener function with the event data
        // Iterate backwards to safely remove one-time listeners
        for (uint i = listeners.length; i > 0;) {
            unchecked {
                --i;
            }
            address listener = listeners[i];

            // Create listener key to get function selector and isOneTime
            // We have emitter and eventName as parameters, so we can reconstruct the key
            bytes32 listenerKey =
                keccak256(abi.encodePacked(emitter, eventName, listener));
            bytes4 functionSelector = _functionSelectorByListener[listenerKey];
            bool isOneTime = _isOneTimeByListener[listenerKey];

            // Call the listener function
            (bool success,) = listener.call(
                abi.encodeWithSelector(functionSelector, eventData)
            );

            // Handle failure based on revertOnFailure flag
            if (!success && revertOnFailure) {
                // Revert the entire transaction if any listener fails
                revert();
            }

            // Remove one-time listeners after calling
            if (isOneTime) {
                // Remove the listener (this may move another element to position i)
                // Since we're iterating backwards, the element moved to i (if any)
                // was already processed at a higher index, so we can safely continue
                _removeListener(eventKey, i, listenerKey);
            }
        }
    }

    /// @inheritdoc CP_IEventBus
    function listenEvent(
        bytes4 emitter,
        string calldata eventName,
        bytes4 listenerFunctionSelector
    ) external onlyModule {
        _registerListener(emitter, eventName, listenerFunctionSelector, false);
    }

    /// @inheritdoc CP_IEventBus
    function listenEventOnce(
        bytes4 emitter,
        string calldata eventName,
        bytes4 listenerFunctionSelector
    ) external onlyModule {
        _registerListener(emitter, eventName, listenerFunctionSelector, true);
    }

    /// @inheritdoc CP_IEventBus
    function unlistenEvent(
        bytes4 emitter,
        string calldata eventName,
        bytes4 listenerFunctionSelector
    ) external onlyModule {
        address listener = msg.sender;

        // Create event key from emitter interfaceId and event name
        bytes32 eventKey = keccak256(abi.encodePacked(emitter, eventName));

        // Create listener key from emitter, eventName, and listener address
        bytes32 listenerKey =
            keccak256(abi.encodePacked(emitter, eventName, listener));

        // Verify this listener is registered for this event
        bytes32 registeredEventKey = _eventKeyByListener[listenerKey];
        if (registeredEventKey != eventKey) {
            // Listener not registered for this event
            return;
        }

        // Verify the function selector matches
        if (
            _functionSelectorByListener[listenerKey] != listenerFunctionSelector
        ) {
            return;
        }

        // Find and remove the listener from the array
        address[] storage listeners = _listenersByEvent[eventKey];
        uint length = listeners.length;
        for (uint i; i < length; ++i) {
            if (listeners[i] == listener) {
                _removeListener(eventKey, i, listenerKey);
                return;
            }
        }
    }

    //--------------------------------------------------------------------------
    // Internal Functions

    /// @dev Internal function to register a listener for an event
    /// @param emitter The interface ID of the emitter module
    /// @param eventName The name of the event
    /// @param listenerFunctionSelector The function selector of the listener function
    /// @param isOneTime Whether this listener should be removed after first call
    function _registerListener(
        bytes4 emitter,
        string calldata eventName,
        bytes4 listenerFunctionSelector,
        bool isOneTime
    ) internal {
        address listener = msg.sender;

        // Create event key from emitter interfaceId and event name
        bytes32 eventKey = keccak256(abi.encodePacked(emitter, eventName));

        // Create listener key from emitter, eventName, and listener address
        bytes32 listenerKey =
            keccak256(abi.encodePacked(emitter, eventName, listener));

        // Check if this listener is already registered for this event
        bytes32 existingEventKey = _eventKeyByListener[listenerKey];
        if (existingEventKey != bytes32(0) && existingEventKey == eventKey) {
            // Already registered, skip
            return;
        }

        // Check if maximum listeners per event has been reached
        if (_listenersByEvent[eventKey].length >= _maxListenersPerEvent) {
            revert EventBus__MaxListenersExceeded();
        }

        // Add listener address to the event's listener array
        _listenersByEvent[eventKey].push(listener);

        // Store function selector and isOneTime flag
        _functionSelectorByListener[listenerKey] = listenerFunctionSelector;
        _isOneTimeByListener[listenerKey] = isOneTime;

        // Store reverse mapping for removal
        _eventKeyByListener[listenerKey] = eventKey;
    }

    /// @dev Internal function to remove a listener from an event
    /// @param eventKey The event key
    /// @param index The index of the listener in the array
    /// @param listenerKey The listener key (keccak256(emitter, eventName, listener))
    function _removeListener(bytes32 eventKey, uint index, bytes32 listenerKey)
        private
    {
        address[] storage listeners = _listenersByEvent[eventKey];
        uint length = listeners.length;

        // Move the last element to the position of the element to remove
        if (index != length - 1) {
            listeners[index] = listeners[length - 1];
        }

        // Remove the last element
        listeners.pop();

        // Clear all mappings for this listener
        delete _functionSelectorByListener[listenerKey];
        delete _isOneTimeByListener[listenerKey];
        delete _eventKeyByListener[listenerKey];
    }
}
