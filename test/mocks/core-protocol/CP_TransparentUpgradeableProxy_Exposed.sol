pragma solidity ^0.8.24;

import {
    CP_TransparentUpgradeableProxy
} from "@cp/CP_TransparentUpgradeableProxy.sol";

import {CP_IBeacon} from "@cp/interfaces/CP_IBeacon.sol";

contract CP_TransparentUpgradeableProxy_Exposed is
    CP_TransparentUpgradeableProxy
{
    bool public upgradeToNewestVersionActive = true;
    uint public upgradeToNewestVersionCalledCounter;

    function flipUpgradeToNewestVersionActive() external view {
        upgradeToNewestVersionActive != upgradeToNewestVersionActive;
    }

    constructor(CP_IBeacon beacon, address initialOwner, bytes memory _data)
        CP_TransparentUpgradeableProxy(beacon, initialOwner, _data)
    {}

    function direct__admin() external view returns (address) {
        return _admin;
    }

    function direct__beacon() external view returns (address) {
        return address(_beacon);
    }

    function direct__implementation() external view returns (address) {
        return _implementation();
    }

    function direct_upgradeToNewestVersion() external {
        upgradeToNewestVersion();
    }

    function upgradeToNewestVersion() internal override {
        upgradeToNewestVersionCalledCounter++;
        if (upgradeToNewestVersionActive) super.upgradeToNewestVersion();
    }
}
