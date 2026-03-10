// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {CP_ModuleMock} from "@mocks/core-protocol/CP_ModuleMock.sol";
import {
    CP_IModuleImplementationMock
} from "@mocks/core-protocol/CP_IModuleImplementationMock.sol";

contract CP_ModuleImplementationV1Mock is
    CP_ModuleMock,
    CP_IModuleImplementationMock
{
    uint public data;

    function initialize(uint _data) external initializer {
        data = _data;
    }

    function getMockVersion() external pure returns (uint) {
        return 1;
    }
}

