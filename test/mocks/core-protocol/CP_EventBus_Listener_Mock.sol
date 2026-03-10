// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    CP_Module,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/CP_Module.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

/**
 * @title CP_EventBus_Listener_Mock
 * @dev Mock listener contract for testing EventBus
 */
contract CP_EventBus_Listener_Mock is CP_Module {
    bytes public lastEventData;
    uint public callCount;
    bool public shouldRevert;
    bytes4 public interfaceId;

    constructor() CP_Module() {}

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    function setInterfaceId(bytes4 _interfaceId) external {
        interfaceId = _interfaceId;
    }

    function setShouldRevert(bool _shouldRevert) external {
        shouldRevert = _shouldRevert;
    }

    /// @dev Listener function for events
    function onEvent(bytes calldata eventData) external {
        if (shouldRevert) {
            revert("Listener reverted");
        }
        lastEventData = eventData;
        callCount++;
    }

    /// @dev Another listener function for testing multiple selectors
    function onEventAlternative(bytes calldata eventData) external {
        if (shouldRevert) {
            revert("Listener reverted");
        }
        lastEventData = eventData;
        callCount++;
    }

    /// @dev Supports interface for testing
    function supportsInterface(bytes4 _interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        if (_interfaceId == interfaceId) {
            return true;
        }
        return super.supportsInterface(_interfaceId);
    }
}
