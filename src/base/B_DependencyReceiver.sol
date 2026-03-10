// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

// Internal Interfaces
import {
    B_IDependencyReceiver
} from "@base/interfaces/B_IDependencyReceiver.sol";

// Internal Dependencies
import {CP_Module} from "@cp/CP_Module.sol";

abstract contract B_DependencyReceiver is B_IDependencyReceiver {
    /// @dev Whether the dependencies have been supplied.
    bool private _dependenciesSupplied = false;

    /// @notice Get the interface IDs of the dependencies of the module.
    /// @return interfaceIds The interface IDs of the dependencies of the module.
    function getDependencyInterfaceIds()
        public
        view
        returns (bytes4[] memory interfaceIds)
    {
        (interfaceIds,) = _getDependencyInterfaceIds(0);
    }

    /// @notice Get the dependencies of the module.
    /// @param  extraSize_ The extra size to be added to the interfaceIds array. Needed to work in multiple levels of inheritance.
    /// @return interfaceIds The interface IDs of the dependencies of the module.
    /// @return writeIndex The index of the next free position in the interfaceIds array.
    function _getDependencyInterfaceIds(uint8 extraSize_)
        internal
        view
        virtual
        returns (bytes4[] memory interfaceIds, uint8 writeIndex)
    {
        return (new bytes4[](extraSize_), 0);
    }

    /// @notice Supply specific dependencies to the module.
    /// @param  dependencies_ The dependencies to supply.
    function supplyDependencies(address[] memory dependencies_) external {
        if (_dependenciesSupplied) {
            revert B_IDependencyReceiver__DependenciesAlreadySupplied();
        }
        _dependenciesSupplied = true;

        _supplyDependencies(dependencies_);
    }

    /// @notice Supply dependencies into the module.
    function _supplyDependencies(
        address[] memory /* dependencies_ */
    )
        internal
        virtual
        returns (uint8 readIndex)
    {
        return 0;
    }
}
