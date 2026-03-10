// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {PR_PoolCreator} from "@pr/PR_PoolCreator.sol";
import {
    CP_IWorkflowCoordinator
} from "@cp/interfaces/CP_IWorkflowCoordinator.sol";

/**
 * @title PR_PoolCreator_Mock
 * @dev Mock implementation for testing the abstract PR_PoolCreator contract
 */
contract PR_PoolCreator_Mock is PR_PoolCreator {
    // Storage for mock behavior
    address public mockPoolAddress =
        address(0x1234567890123456789012345678901234567890);
    uint128 public mockLiquidity = 1000;
    uint public mockAmount0;
    uint public mockAmount1;
    bool public shouldRevert;

    function init(
        CP_IWorkflowCoordinator orchestrator_,
        Metadata memory metadata,
        bytes memory configData
    ) external override initializer {
        __PoolCreatorInit(orchestrator_, metadata, configData);
    }

    function supportsInterface(bytes4 interfaceId)
        public
        view
        virtual
        override(PR_PoolCreator)
        returns (bool)
    {
        return super.supportsInterface(interfaceId);
    }

    // Mock implementation of abstract method
    function createPoolAndAddLiquidity(
        address, /* token0 */
        address, /* token1 */
        uint amount0Desired,
        uint amount1Desired,
        uint160 /* sqrtPriceX96 */
    )
        internal
        virtual
        override
        returns (
            address poolAddress,
            uint128 liquidity,
            uint amount0,
            uint amount1
        )
    {
        if (shouldRevert) {
            revert("Mock pool creation failed");
        }
        // If mockAmount0/Amount1 are not set (0), use desired amounts (matching PR_PoolCreatorMock behavior)
        // Otherwise use configured mock values
        return (
            mockPoolAddress,
            mockLiquidity,
            mockAmount0 == 0 ? amount0Desired : mockAmount0,
            mockAmount1 == 0 ? amount1Desired : mockAmount1
        );
    }

    // Helper functions to configure mock behavior
    function setMockReturnValues(
        address _poolAddress,
        uint128 _liquidity,
        uint _amount0,
        uint _amount1
    ) external {
        mockPoolAddress = _poolAddress;
        mockLiquidity = _liquidity;
        mockAmount0 = _amount0;
        mockAmount1 = _amount1;
    }

    function setShouldRevert(bool _shouldRevert) external {
        shouldRevert = _shouldRevert;
    }
}
