import { expect } from 'chai';
import { ethers } from 'hardhat';
import { time } from '@nomicfoundation/hardhat-network-helpers';

describe('AssetBridge', function () {
  async function deployFixture() {
    const [admin, backendSigner, bridgeOperator, owner, recipient, relayer] = await ethers.getSigners();
    const rewardNFT = await ethers.deployContract('RewardNFT', [
      admin.address,
      backendSigner.address,
      100,
      'ipfs://arenax-rewards/',
      admin.address,
      500,
    ]);
    const bridge = await ethers.deployContract('AssetBridge', [
      admin.address,
      await rewardNFT.getAddress(),
      bridgeOperator.address,
    ]);
    await rewardNFT.grantRole(await rewardNFT.BRIDGE_ROLE(), await bridge.getAddress());

    return { bridge, rewardNFT, admin, backendSigner, bridgeOperator, owner, recipient, relayer };
  }

  async function mintReward(rewardNFT: any, backendSigner: any, recipient: string, request: string) {
    const requestId = ethers.id(request);
    const deadline = BigInt((await time.latest()) + 3_600);
    const network = await ethers.provider.getNetwork();
    const signature = await backendSigner.signTypedData(
      {
        name: 'ArenaX Reward',
        version: '1',
        chainId: network.chainId,
        verifyingContract: await rewardNFT.getAddress(),
      },
      {
        MintRequest: [
          { name: 'recipient', type: 'address' },
          { name: 'requestId', type: 'bytes32' },
          { name: 'deadline', type: 'uint256' },
        ],
      },
      { recipient, requestId, deadline },
    );
    await rewardNFT.mintReward(recipient, requestId, deadline, signature);
  }

  it('burns an owned reward after creating a bridge-out request', async function () {
    const { bridge, rewardNFT, admin, backendSigner, owner, recipient } = await deployFixture();
    await mintReward(rewardNFT, backendSigner, owner.address, 'bridge-out-reward');
    await bridge.connect(admin).setDestinationChain(137, true);

    await expect(bridge.connect(owner).requestBridgeOut(1, 137, recipient.address)).to.emit(bridge, 'BridgeOutRequested');
    await expect(rewardNFT.ownerOf(1)).to.be.revertedWithCustomError(rewardNFT, 'ERC721NonexistentToken');
    expect(await rewardNFT.totalSupply()).to.equal(0);
  });

  it('mints an operator-authorized inbound reward only once', async function () {
    const { bridge, rewardNFT, admin, bridgeOperator, recipient, relayer } = await deployFixture();
    const sourceChainId = 80_002n;
    const deadline = BigInt((await time.latest()) + 3_600);
    const bridgeIn = {
      transferId: ethers.id('amoy:0xabc:17'),
      sourceChainId,
      recipient: recipient.address,
      tokenId: 77n,
      deadline,
    };
    await bridge.connect(admin).setSourceChain(sourceChainId, true);

    const network = await ethers.provider.getNetwork();
    const signature = await bridgeOperator.signTypedData(
      {
        name: 'ArenaX Asset Bridge',
        version: '1',
        chainId: network.chainId,
        verifyingContract: await bridge.getAddress(),
      },
      {
        BridgeIn: [
          { name: 'transferId', type: 'bytes32' },
          { name: 'sourceChainId', type: 'uint256' },
          { name: 'recipient', type: 'address' },
          { name: 'tokenId', type: 'uint256' },
          { name: 'deadline', type: 'uint256' },
        ],
      },
      bridgeIn,
    );

    await expect(bridge.connect(relayer).completeBridgeIn(bridgeIn, signature))
      .to.emit(bridge, 'BridgeInCompleted')
      .withArgs(bridgeIn.transferId, sourceChainId, bridgeIn.tokenId, recipient.address);
    expect(await rewardNFT.ownerOf(77)).to.equal(recipient.address);
    expect(await bridge.isBridgeTransferProcessed(bridgeIn.transferId)).to.equal(true);

    await expect(bridge.completeBridgeIn(bridgeIn, signature))
      .to.be.revertedWithCustomError(bridge, 'BridgeTransferAlreadyProcessed')
      .withArgs(bridgeIn.transferId);
  });
});
