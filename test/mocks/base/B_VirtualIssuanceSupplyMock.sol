// SPDX-License-Identifier: GPL-3.0-or-later
pragma solidity ^0.8.24;

import {B_VirtualIssuanceSupply} from "@base/B_VirtualIssuanceSupply.sol";

contract B_VirtualIssuanceSupplyMock is B_VirtualIssuanceSupply {
    function setVirtualIssuanceSupply(uint _virtualSupply)
        external
        virtual
        override(B_VirtualIssuanceSupply)
    {
        _setVirtualIssuanceSupply(_virtualSupply);
    }

    function addVirtualIssuanceAmount(uint _amount) external {
        super._addVirtualIssuanceAmount(_amount);
    }

    function subVirtualIssuanceAmount(uint _amount) external {
        super._subVirtualIssuanceAmount(_amount);
    }
}
