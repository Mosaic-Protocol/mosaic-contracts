// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {
    PR_IUniswapV3PoolCreator
} from "@pr/interfaces/PR_IUniswapV3PoolCreator.sol";

contract PR_PositionManagerUniswapMock {
    // Reference to the factory mock to register created pools
    address public factory;

    constructor(address _factory) {
        factory = _factory;
    }

    // Mock implementation that simulates minting a position
    function mint(PR_IUniswapV3PoolCreator.MintParams calldata params)
        external
        payable
        returns (uint tokenId, uint128 liquidity, uint amount0, uint amount1)
    {
        // For testing purposes, we'll return the desired amounts
        // In a real implementation, this would interact with the actual pool
        amount0 = params.amount0Desired;
        amount1 = params.amount1Desired;

        // Calculate a mock liquidity amount (simplified)
        liquidity = uint128((amount0 * amount1) / 1e18); // Simple geometric mean approximation

        // Generate a mock token ID (incrementing counter)
        tokenId = uint(
            keccak256(
                abi.encodePacked(
                    params.token0, params.token1, params.fee, block.timestamp
                )
            )
        );

        // Emit a mock event for testing
        emit PositionMinted(tokenId, liquidity, amount0, amount1);
    }

    function createAndInitializePoolIfNecessary(
        address token0,
        address token1,
        uint24 fee,
        uint160 sqrtPriceX96
    ) external payable returns (address pool) {
        // Check if pool already exists in factory
        (bool success, bytes memory data) = factory.staticcall(
            abi.encodeWithSignature(
                "getPool(address,address,uint24)", token0, token1, fee
            )
        );

        if (success && data.length > 0) {
            pool = abi.decode(data, (address));
            if (pool != address(0)) {
                // Pool already exists, return it
                return pool;
            }
        }

        // Create new pool through factory
        (success, data) = factory.call(
            abi.encodeWithSignature(
                "createPool(address,address,uint24)", token0, token1, fee
            )
        );

        require(success, "Failed to create pool");
        pool = abi.decode(data, (address));

        // Initialize the pool
        (success,) = pool.call(
            abi.encodeWithSignature("initialize(uint160)", sqrtPriceX96)
        );
        require(success, "Failed to initialize pool");

        // Emit a mock event for testing
        emit PoolCreated(pool, token0, token1, fee, sqrtPriceX96);
    }

    event PositionMinted(
        uint indexed tokenId, uint128 liquidity, uint amount0, uint amount1
    );

    event PoolCreated(
        address indexed pool,
        address token0,
        address token1,
        uint24 fee,
        uint160 sqrtPriceX96
    );
}
