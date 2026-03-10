// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.24;

import {B_VirtualCollateralSupply} from "@base/B_VirtualCollateralSupply.sol";

contract B_VirtualCollateralSupplyMock is B_VirtualCollateralSupply {
    function setVirtualCollateralSupply(uint _virtualSupply)
        external
        virtual
        override(B_VirtualCollateralSupply)
    {
        _setVirtualCollateralSupply(_virtualSupply);
    }

    function addVirtualCollateralAmount(uint _amount) external {
        super._addVirtualCollateralAmount(_amount);
    }

    function subVirtualCollateralAmount(uint _amount) external {
        super._subVirtualCollateralAmount(_amount);
    }
}
