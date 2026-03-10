// SPDX-License-Identifier: MIT
pragma solidity ^0.8.18;

import {Script} from "forge-std/Script.sol";

contract HelperConfig is Script {
    struct NetworkConfig {
        address deployer;
        address communityMultisig;
        address teamMultisig;
        address treasury;
        address uniswapV3PoolFactory;
        address uniswapV3PositionManager;
        address uniswapV4PoolManager;
        address uniswapV4UniversalRouter;
        address uniswapV4PositionManager;
        address weth;
        address usdc;
        address umaOoV3;
    }

    NetworkConfig public activeNetworkConfig;

    /// @notice One-line getters for use in scripts (avoids tuple destructuring)
    function getDeployer() public view returns (address) {
        return activeNetworkConfig.deployer;
    }

    function getCommunityMultisig() public view returns (address) {
        return activeNetworkConfig.communityMultisig;
    }

    function getTeamMultisig() public view returns (address) {
        return activeNetworkConfig.teamMultisig;
    }

    function getTreasury() public view returns (address) {
        return activeNetworkConfig.treasury;
    }

    function getUniswapV3PoolFactory() public view returns (address) {
        return activeNetworkConfig.uniswapV3PoolFactory;
    }

    function getUniswapV3PositionManager() public view returns (address) {
        return activeNetworkConfig.uniswapV3PositionManager;
    }

    function getUniswapV4PoolManager() public view returns (address) {
        return activeNetworkConfig.uniswapV4PoolManager;
    }

    function getUniswapV4UniversalRouter() public view returns (address) {
        return activeNetworkConfig.uniswapV4UniversalRouter;
    }

    function getUniswapV4PositionManager() public view returns (address) {
        return activeNetworkConfig.uniswapV4PositionManager;
    }

    function getWeth() public view returns (address) {
        return activeNetworkConfig.weth;
    }

    function getUsdc() public view returns (address) {
        return activeNetworkConfig.usdc;
    }

    function getUmaOoV3() public view returns (address) {
        return activeNetworkConfig.umaOoV3;
    }

    constructor() {
        if (block.chainid == 1) {
            activeNetworkConfig = getMainnetConfig();
        } else if (block.chainid == 11_155_111) {
            activeNetworkConfig = getSepoliaConfig();
            // } else if (block.chainid == 31_337) {
            //     activeNetworkConfig = getOrCreateAnvilConfig();
        } else {
            revert("Network not supported");
        }
    }

    function getMainnetConfig() public view returns (NetworkConfig memory) {
        return NetworkConfig({
            deployer: vm.envAddress("DEPLOYER_ADDRESS"),
            communityMultisig: 0x0000000000000000000000000000000000000000, // TODO: Replace with actual deployer address
            teamMultisig: 0x0000000000000000000000000000000000000000, // TODO: Replace with actual deployer address
            treasury: 0x0000000000000000000000000000000000000000, // TODO: Replace with actual deployer address
            uniswapV3PoolFactory: 0x1F98431c8aD98523631AE4a59f267346ea31F984,
            uniswapV3PositionManager: 0xC36442b4a4522E871399CD717aBDD847Ab11FE88,
            uniswapV4PoolManager: 0x000000000004444c5dc75cB358380D2e3dE08A90,
            uniswapV4UniversalRouter: 0x66a9893cC07D91D95644AEDD05D03f95e1dBA8Af,
            uniswapV4PositionManager: 0xbD216513d74C8cf14cf4747E6AaA6420FF64ee9e,
            weth: 0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2,
            usdc: 0xA0b86991c6218b36c1d19D4a2e9Eb0cE3606eB48,
            umaOoV3: 0xfb55F43fB9F48F63f9269DB7Dde3BbBe1ebDC0dE
        });
    }

    function getSepoliaConfig() public view returns (NetworkConfig memory) {
        return NetworkConfig({
            deployer: vm.envAddress("DEPLOYER_ADDRESS"),
            communityMultisig: 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175,
            teamMultisig: 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175,
            treasury: 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175,
            uniswapV3PoolFactory: 0x4752ba5DBc23f44D87826276BF6Fd6b1C372aD24,
            uniswapV3PositionManager: 0x27F971cb582BF9E50F397e4d29a5C7A34f11faA2,
            uniswapV4PoolManager: 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543,
            uniswapV4UniversalRouter: 0x3A9D48AB9751398BbFa63ad67599Bb04e4BdF98b,
            uniswapV4PositionManager: 0x429ba70129df741B2Ca2a85BC3A2a3328e5c09b4,
            weth: 0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9,
            usdc: 0xf08A50178dfcDe18524640EA6618a1f965821715,
            umaOoV3: 0xFd9e2642a170aDD10F53Ee14a93FcF2F31924944
        });
    }

    // function getOrCreateAnvilConfig() public returns (NetworkConfig memory) {
    //     if (activeNetworkConfig.deployer != address(0)) {
    //         return activeNetworkConfig;
    //     }

    //     vm.startBroadcast();
    //     // deploy mocks here
    //     vm.stopBroadcast();

    // return NetworkConfig({
    //     deployer: vm.envAddress("DEPLOYER_ADDRESS"),
    //     communityMultisig: 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175,
    //     teamMultisig: 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175,
    //     treasury: 0x7a0cCa02E9Bc34205C72bB15B277d7559669F175,
    //     uniswapV3PoolFactory: 0x4752ba5DBc23f44D87826276BF6Fd6b1C372aD24,
    //     uniswapV3PositionManager: 0x27F971cb582BF9E50F397e4d29a5C7A34f11faA2,
    //     uniswapV4PoolManager: 0xE03A1074c86CFeDd5C142C4F04F1a1536e203543,
    //     uniswapV4UniversalRouter: 0x3A9D48AB9751398BbFa63ad67599Bb04e4BdF98b,
    //     uniswapV4PositionManager: 0x429ba70129df741B2Ca2a85BC3A2a3328e5c09b4,
    //     weth: 0x7b79995e5f793A07Bc00c21412e50Ecae098E7f9,
    //     usdc: 0xf08A50178dfcDe18524640EA6618a1f965821715,
    //     umaOoV3: 0xFd9e2642a170aDD10F53Ee14a93FcF2F31924944
    // });
    // }
}
