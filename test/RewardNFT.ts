import { expect } from 'chai';
import { ethers } from 'hardhat';
import { time } from '@nomicfoundation/hardhat-network-helpers';

describe('RewardNFT', function () {
  async function deployRewardNFT() {
    const [admin, backendSigner, recipient, other] = await ethers.getSigners();
    const rewardNFT = await ethers.deployContract('RewardNFT', [
      admin.address,
      backendSigner.address,
      3,
      'ipfs://arenax-rewards/',
      admin.address,
      500,
    ]);

    return { rewardNFT, admin, backendSigner, recipient, other };
  }

  async function signMint(
    rewardNFT: Awaited<ReturnType<typeof ethers.deployContract>>,
    signer: Awaited<ReturnType<typeof ethers.getSigners>>[number],
    recipient: string,
    requestId: string,
    deadline: bigint,
  ) {
    const network = await ethers.provider.getNetwork();
    return signer.signTypedData(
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
  }

  it('mints a signed reward and resolves collection metadata', async function () {
    const { rewardNFT, backendSigner, recipient } = await deployRewardNFT();
    const requestId = ethers.id('match-042:winner');
    const deadline = BigInt((await time.latest()) + 3_600);
    const signature = await signMint(rewardNFT, backendSigner, recipient.address, requestId, deadline);

    await expect(rewardNFT.connect(recipient).mintReward(recipient.address, requestId, deadline, signature))
      .to.emit(rewardNFT, 'RewardMinted')
      .withArgs(recipient.address, 1, requestId);

    expect(await rewardNFT.ownerOf(1)).to.equal(recipient.address);
    expect(await rewardNFT.tokenURI(1)).to.equal('ipfs://arenax-rewards/1');
    expect(await rewardNFT.totalSupply()).to.equal(1);
  });

  it('rejects an expired, invalid, or previously consumed authorization', async function () {
    const { rewardNFT, backendSigner, recipient, other } = await deployRewardNFT();
    const requestId = ethers.id('match-043:finalist');
    const deadline = BigInt((await time.latest()) + 3_600);
    const signature = await signMint(rewardNFT, backendSigner, recipient.address, requestId, deadline);

    await expect(rewardNFT.mintReward(recipient.address, requestId, deadline, signature)).to.not.be.reverted;
    await expect(rewardNFT.mintReward(recipient.address, requestId, deadline, signature))
      .to.be.revertedWithCustomError(rewardNFT, 'MintRequestAlreadyProcessed')
      .withArgs(requestId);

    const secondRequest = ethers.id('match-044:invalid');
    const invalidSignature = await signMint(rewardNFT, other, recipient.address, secondRequest, deadline);
    await expect(rewardNFT.mintReward(recipient.address, secondRequest, deadline, invalidSignature)).to.be.revertedWithCustomError(
      rewardNFT,
      'InvalidMintSignature',
    );

    const expiredRequest = ethers.id('match-045:expired');
    const expiredAt = BigInt((await time.latest()) - 1);
    const expiredSignature = await signMint(rewardNFT, backendSigner, recipient.address, expiredRequest, expiredAt);
    await expect(rewardNFT.mintReward(recipient.address, expiredRequest, expiredAt, expiredSignature)).to.be.revertedWithCustomError(
      rewardNFT,
      'MintRequestExpired',
    );
  });

  it('keeps mint administration separate from the backend signer', async function () {
    const { rewardNFT, admin, backendSigner, other } = await deployRewardNFT();

    await expect(rewardNFT.connect(other).setBackendSigner(other.address)).to.be.revertedWithCustomError(
      rewardNFT,
      'AccessControlUnauthorizedAccount',
    );
    await expect(rewardNFT.connect(admin).setBackendSigner(other.address))
      .to.emit(rewardNFT, 'BackendSignerUpdated')
      .withArgs(backendSigner.address, other.address);
    await rewardNFT.connect(admin).setBaseURI('https://api.arenax.gg/rewards/');

    expect(await rewardNFT.backendSigner()).to.equal(other.address);
  });
});
