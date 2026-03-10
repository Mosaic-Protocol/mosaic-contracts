// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.0;

// Internal Interfaces
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

interface B_IDependencyReceiver {
    /// @notice Get the interface IDs of the dependencies of the module.
    /// @return interfaceId The interface IDs of the dependencies of the module.
    function getDependencyInterfaceIds()
        external
        view
        returns (bytes4[] memory interfaceId);

    /// @notice Supply specific dependencies of the module.
    /// @param  dependencies_ The dependencies to supply.
    function supplyDependencies(address[] memory dependencies_) external;

    /// @notice The dependencies have already been supplied.
    error B_IDependencyReceiver__DependenciesAlreadySupplied();
}
