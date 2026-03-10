// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import "@oz/proxy/utils/Initializable.sol";

import {CP_ModuleMock} from "@mocks/core-protocol/CP_ModuleMock.sol";
import {
    CP_IModuleImplementationMock
} from "@mocks/core-protocol/CP_IModuleImplementationMock.sol";

contract CP_ModuleImplementationV2Mock is
    CP_ModuleMock,
    CP_IModuleImplementationMock
{
    uint public data;

    function initialize(uint data_) external initializer {
        data = data_;
    }

    function getMockVersion() external pure returns (uint) {
        return 2;
    }
}

