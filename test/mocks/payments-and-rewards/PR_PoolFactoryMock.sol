// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

contract PR_PoolFactoryMock {
    mapping(bytes32 => address) private pools;
    uint private poolCounter;

    function createPool(address tokenA, address tokenB, uint24 fee)
        external
        returns (address pool)
    {
        // Create a deterministic pool address based on token addresses and fee
        bytes32 poolKey = keccak256(abi.encodePacked(tokenA, tokenB, fee));

        // If pool already exists, return it
        if (pools[poolKey] != address(0)) {
            return pools[poolKey];
        }

        // Create a new mock pool address
        pool = address(new PoolMock());
        pools[poolKey] = pool;
        poolCounter++;

        return pool;
    }

    function getPool(address tokenA, address tokenB, uint24 fee)
        external
        view
        returns (address pool)
    {
        bytes32 poolKey = keccak256(abi.encodePacked(tokenA, tokenB, fee));
        return pools[poolKey];
    }
}

interface Pool {
    function initialize(uint160 sqrtPriceX96) external;
}

contract PoolMock is Pool {
    uint160 private sqrtPriceX96;
    bool private initialized;
    int24 private currentTick;
    uint24 private fee;

    function initialize(uint160 _sqrtPriceX96) external override {
        require(!initialized, "Pool already initialized");
        sqrtPriceX96 = _sqrtPriceX96;
        initialized = true;

        // For testing purposes, set a fixed tick value
        // This is a simplified implementation for mock testing
        currentTick = 0; // Fixed tick for testing
    }

    function getSqrtPriceX96() external view returns (uint160) {
        return sqrtPriceX96;
    }

    function isInitialized() external view returns (bool) {
        return initialized;
    }

    // Implement slot0() function that returns pool state
    function slot0()
        external
        view
        returns (
            uint160 sqrtPriceX96_,
            int24 tick,
            uint16 observationIndex,
            uint16 observationCardinality,
            uint16 observationCardinalityNext,
            uint8 feeProtocol,
            bool unlocked
        )
    {
        return (
            sqrtPriceX96,
            currentTick,
            0, // observationIndex
            1, // observationCardinality
            1, // observationCardinalityNext
            0, // feeProtocol
            true // unlocked
        );
    }

    // Implement tickSpacing() function
    function tickSpacing() external pure returns (int24) {
        // For testing, return a standard tick spacing based on fee
        // This is a simplified implementation
        return 60; // Standard tick spacing for 0.3% fee
    }
}
