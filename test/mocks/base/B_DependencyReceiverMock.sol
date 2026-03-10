// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {B_DependencyReceiver} from "@base/B_DependencyReceiver.sol";
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";
import {
    CP_Module,
    CP_IModule,
    CP_IWorkflowCoordinator
} from "@cp/CP_Module.sol";
import {IERC165} from "forge-std/interfaces/IERC165.sol";

/**
 * @title B_DependencyReceiverMock
 * @dev Mock contract for testing B_DependencyReceiver
 */
contract B_DependencyReceiverMock is B_DependencyReceiver, CP_Module {
    bytes4[] private _dependencyInterfaceIds;
    address[] private _suppliedDependencies;
    uint8 private _readIndex;

    constructor() CP_Module() {}

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        CP_IModule.Metadata memory metadata,
        bytes memory
    ) external override(CP_Module) initializer {
        __Module_init(orchestrator_, metadata);
    }

    /// @dev Set dependency interface IDs for testing
    function setDependencyInterfaceIds(bytes4[] memory interfaceIds) external {
        _dependencyInterfaceIds = interfaceIds;
    }

    /// @dev Override _getDependencyInterfaceIds to return configured interface IDs
    /// @notice Now that _getDependencyInterfaceIds is view, we can access storage and return
    ///         the configured interface IDs for testing.
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        override
        returns (bytes4[] memory interfaceIds, uint8 writeIndex)
    {
        // If IDs are configured, return them with extraSize
        if (_dependencyInterfaceIds.length > 0) {
            uint totalSize = _dependencyInterfaceIds.length + extraSize_;
            interfaceIds = new bytes4[](totalSize);

            for (uint i = 0; i < _dependencyInterfaceIds.length; i++) {
                interfaceIds[i] = _dependencyInterfaceIds[i];
            }

            return (interfaceIds, uint8(_dependencyInterfaceIds.length));
        }
        // Otherwise return empty array with extraSize
        return (new bytes4[](extraSize_), 0);
    }

    /// @dev Override to track supplied dependencies
    function _supplyDependencies(address[] memory dependencies_)
        internal
        override
        returns (uint8 readIndex)
    {
        _suppliedDependencies = dependencies_;
        _readIndex = uint8(dependencies_.length);
        return _readIndex;
    }

    /// @dev Get supplied dependencies for testing
    function getSuppliedDependencies()
        external
        view
        returns (address[] memory)
    {
        return _suppliedDependencies;
    }

    /// @dev Get read index for testing
    function getReadIndex() external view returns (uint8) {
        return _readIndex;
    }

    /// @dev Supports interface check
    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(CP_Module)
        returns (bool)
    {
        return interfaceId == type(B_IDependencyReceiver).interfaceId
            || super.supportsInterface(interfaceId);
    }
}
