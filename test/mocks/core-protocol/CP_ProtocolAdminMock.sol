// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {CP_IProtocolAdmin} from "@cp/interfaces/CP_IProtocolAdmin.sol";
import {CP_IFeeRegistry} from "@cp/interfaces/CP_IFeeRegistry.sol";

import {CP_IModule} from "@cp/interfaces/CP_IModule.sol";
import {CP_IModuleFactory} from "@cp/interfaces/CP_IModuleFactory.sol";

import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

contract CP_ProtocolAdminMock is CP_IProtocolAdmin {
    address feeManager;

    uint public howManyCalls;
    //--------------------------------------------------------------------------
    // Initialization

    function init(address, address, uint, address, address) external {}

    function moduleFactoryInitCallback(CP_IBeacon[] calldata) external {
        howManyCalls++;
    }

    //--------------------------------------------------------------------------
    // Getter Functions

    function getBeaconTimelock(address)
        external
        view
        returns (Timelock memory)
    {}

    function getLinkedBeacons() external view returns (CP_IBeacon[] memory) {}

    //--------------------------------------------------------------------------
    // FeeManager

    function getFeeManager() external view returns (address) {
        return feeManager;
    }

    function setFeeManager(address newFeeManager) external {
        feeManager = newFeeManager;
    }

    function getModuleFactory() external pure returns (address) {
        return address(0);
    }

    function setModuleFactory(address) external {}

    function setFeeManagerMaxFee(uint) external {}

    function setFeeManagerDefaultProtocolTreasury(address) external {}

    function setFeeManagerWorkflowTreasuries(address workflow, address treasury)
        external
    {
        CP_IFeeRegistry(feeManager).setWorkflowTreasury(workflow, treasury);
    }

    function setFeeManagerDefaultCollateralFee(uint) external {}

    function setFeeManagerDefaultIssuanceFee(uint) external {}

    function setFeeManagerCollateralWorkflowFee(
        address workflow,
        address module,
        bytes4 functionSelector,
        bool set,
        uint fee
    ) external {
        CP_IFeeRegistry(feeManager)
            .setCollateralWorkflowFee(
                workflow, module, functionSelector, set, fee
            );
    }

    function setFeeManagerIssuanceWorkflowFee(
        address workflow,
        address module,
        bytes4 functionSelector,
        bool set,
        uint fee
    ) external {
        CP_IFeeRegistry(feeManager)
            .setIssuanceWorkflowFee(
                workflow, module, functionSelector, set, fee
            );
    }

    //--------------------------------------------------------------------------
    // Factory Functions

    function registerMetadataInModuleFactory(
        CP_IModule.Metadata memory metadata,
        CP_IBeacon beacon
    ) external {}

    function registerNonModuleBeacon(CP_IBeacon beacon) external {}

    //--------------------------------------------------------------------------
    // Beacon Functions

    //---------------------------
    // Upgrade

    function upgradeBeaconWithTimelock(
        address beacon,
        address newImplementation,
        uint newMinorVersion,
        uint newPatchVersion
    ) external {}

    function triggerUpgradeBeaconWithTimelock(address) external {}

    function cancelUpgrade(address) external {}

    function setTimelockPeriod(uint) external {}

    //---------------------------
    // Emergency Shutdown

    function initiateBeaconShutdown(address) external {}
    function initiateBeaconShutdownForAllLinkedBeacons() external {}

    function forceUpgradeBeaconAndRestartImplementation(
        address,
        address,
        uint,
        uint
    ) external {}

    function restartBeaconImplementation(address) external {}
    //---------------------------
    // Ownable2Step

    function acceptOwnership(address) external {}
}
