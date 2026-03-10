// SPDX-License-Identifier: LGPL-3.0-only
pragma solidity ^0.8.24;

import {IUniswapV3Pool} from "v3-core/contracts/interfaces/IUniswapV3Pool.sol";
import {
    PR_IUniswapV3PoolCreator
} from "@pr/interfaces/PR_IUniswapV3PoolCreator.sol";

/**
 * @title   Uniswap V3 Pool and Liquidity Manager Library
 *
 * @notice  Library for creating Uniswap V3 pools and adding liquidity
 *
 * @dev     This library provides functionality to create and initialize
 *          Uniswap V3 pools and add liquidity to them using the
 *          NonfungiblePositionManager.
 *
 * @author  Mosaic
 */
library PR_UniswapV3PoolCreator {
    /**
     * @notice Creates a Uniswap V3 pool and adds liquidity to it
     * @param positionManager The address of the NonfungiblePositionManager
     * @param token0 The address of the first token
     * @param token1 The address of the second token
     * @param amount0Desired The desired amount of token0 to add
     * @param amount1Desired The desired amount of token1 to add
     * @param sqrtPriceX96 The initial sqrt price of the pool
     * @return poolAddress The address of the created pool
     * @return liquidity The amount of liquidity added
     * @return amount0 The actual amount of token0 added
     * @return amount1 The actual amount of token1 added
     */
    function createPoolAndAddLiquidity(
        address positionManager,
        address token0,
        address token1,
        uint amount0Desired,
        uint amount1Desired,
        uint160 sqrtPriceX96
    )
        internal
        returns (
            address poolAddress,
            uint128 liquidity,
            uint amount0,
            uint amount1
        )
    {
        poolAddress = PR_IUniswapV3PoolCreator(positionManager)
            .createAndInitializePoolIfNecessary(
                token0, token1, 3000, sqrtPriceX96
            );

        (, int24 currentTick,,,,,) = IUniswapV3Pool(poolAddress).slot0();

        int24 spacing = IUniswapV3Pool(poolAddress).tickSpacing();

        int24 tickLower = currentTick - (currentTick % spacing);

        // Add liquidity to the pool using NonfungiblePositionManager.
        PR_IUniswapV3PoolCreator.MintParams memory params =
            PR_IUniswapV3PoolCreator.MintParams({
                token0: token0,
                token1: token1,
                fee: 3000,
                tickLower: tickLower,
                tickUpper: tickLower + spacing,
                amount0Desired: amount0Desired,
                amount1Desired: amount1Desired,
                amount0Min: 0,
                amount1Min: 0,
                recipient: address(this),
                deadline: block.timestamp + 300
            });

        (, liquidity, amount0, amount1) =
            PR_IUniswapV3PoolCreator(positionManager).mint(params);
    }
}
