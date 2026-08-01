import { expect } from 'chai';
import { ethers } from 'hardhat';

describe('Treasury', function () {
  async function deployTreasury() {
    const [admin, guardian, depositor, recipient, other] = await ethers.getSigners();
    const treasury = await ethers.deployContract('Treasury', [admin.address, guardian.address]);
    return { treasury, admin, guardian, depositor, recipient, other };
  }

  it('records deposits and executes a release ID only once', async function () {
    const { treasury, admin, depositor, recipient } = await deployTreasury();
    const amount = ethers.parseEther('2');
    const releaseAmount = ethers.parseEther('0.75');
    const reference = ethers.id('marketplace-fees:epoch-14');
    const releaseId = ethers.id('ops:grant:2026-03');

    await expect(treasury.connect(depositor).deposit(reference, { value: amount }))
      .to.emit(treasury, 'NativeDeposited')
      .withArgs(depositor.address, amount, reference);

    await expect(treasury.connect(admin).releaseNative(releaseId, recipient.address, releaseAmount))
      .to.changeEtherBalance(recipient, releaseAmount)
      .and.to.emit(treasury, 'NativeReleased')
      .withArgs(releaseId, recipient.address, releaseAmount);

    expect(await treasury.isReleaseExecuted(releaseId)).to.equal(true);
    await expect(treasury.connect(admin).releaseNative(releaseId, recipient.address, 1)).to.be.revertedWithCustomError(
      treasury,
      'ReleaseAlreadyExecuted',
    );
  });

  it('lets a guardian pause releases while the admin retains recovery authority', async function () {
    const { treasury, admin, guardian, depositor, recipient, other } = await deployTreasury();
    await treasury.connect(depositor).deposit(ethers.id('reserve'), { value: ethers.parseEther('1') });
    const releaseId = ethers.id('ops:paused-release');

    await expect(treasury.connect(other).releaseNative(releaseId, recipient.address, 1)).to.be.revertedWithCustomError(
      treasury,
      'AccessControlUnauthorizedAccount',
    );
    await treasury.connect(guardian).pause();
    await expect(treasury.connect(admin).releaseNative(releaseId, recipient.address, 1)).to.be.revertedWithCustomError(
      treasury,
      'EnforcedPause',
    );
    await treasury.connect(admin).unpause();
    await expect(treasury.connect(admin).releaseNative(releaseId, recipient.address, 1)).to.not.be.reverted;
  });
});
