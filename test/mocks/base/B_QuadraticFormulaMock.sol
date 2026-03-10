// SPDX-License-Identifier: UNLICENSED
pragma solidity ^0.8.24;

import {B_IQuadraticFormula} from "@base/interfaces/B_IQuadraticFormula.sol";
import {ERC165} from "@oz/utils/introspection/ERC165.sol";

contract B_QuadraticFormulaMock is B_IQuadraticFormula, ERC165 {
    function calculatePurchaseReturn(
        uint, /* _supply */
        uint, /* _connectorBalance */
        uint32, /* _connectorWeight */
        uint _depositAmount
    ) public pure returns (uint) {
        // Simple mock implementation - return the deposit amount
        return _depositAmount;
    }

    function calculateSaleReturn(
        uint, /* _supply */
        uint, /* _connectorBalance */
        uint32, /* _connectorWeight */
        uint _sellAmount
    )
        public
        pure
        returns (uint)
    {
        // Simple mock implementation - return the sell amount
        return _sellAmount;
    }

    function calculateCrossConnectorReturn(
        uint, /* _fromConnectorBalance */
        uint32, /* _fromConnectorWeight */
        uint, /* _toConnectorBalance */
        uint32, /* _toConnectorWeight */
        uint _amount
    ) public pure returns (uint) {
        // Simple mock implementation - return the amount
        return _amount;
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        override(ERC165)
        returns (bool)
    {
        return interfaceId == type(B_IQuadraticFormula).interfaceId
            || super.supportsInterface(interfaceId);
    }
}
