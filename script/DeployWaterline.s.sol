// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console2} from "forge-std/Script.sol";
import {WaterlineDeal} from "../src/WaterlineDeal.sol";

/// @notice Deploys WaterlineDeal bound to Zama's official BSC Testnet cUSDCMock (ERC-7984).
contract DeployWaterline is Script {
    // Official Zama BSC Testnet cUSDCMock (chainId 97)
    address public constant BSC_TESTNET_CUSDC = 0xbD875FBC6048461f703691793049Da082CeF9e78;

    function run() external returns (WaterlineDeal deployed) {
        address tokenAddr = vm.envOr("CUSDC_ADDRESS", BSC_TESTNET_CUSDC);
        vm.startBroadcast();
        deployed = new WaterlineDeal(tokenAddr);
        vm.stopBroadcast();
        console2.log("WaterlineDeal deployed at:", address(deployed));
        console2.log("Bound to cUSDCMock:", tokenAddr);
    }
}
