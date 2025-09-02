/**
 * Jest setup file for AO-AIA Client tests
 */

// Mock @permaweb/aoconnect since it requires network access
jest.mock('@permaweb/aoconnect', () => ({
  connect: jest.fn(() => ({
    message: jest.fn(),
    result: jest.fn(),
    dryrun: jest.fn(),
    spawn: jest.fn(),
    results: jest.fn()
  })),
  createDataItemSigner: jest.fn(() => ({
    sign: jest.fn()
  }))
}));

// Mock ulid
jest.mock('ulid', () => ({
  ulid: jest.fn(() => '01FXYZ123456789ABCDEF')
}));

// Global test utilities
(global as any).mockWallet = {
  kty: 'RSA',
  n: 'mock-n-value',
  e: 'AQAB',
  d: 'mock-d-value'
};

(global as any).mockProcessId = 'mock-process-id-123';

// Console suppression for cleaner test output
const originalConsole = console;
global.console = {
  ...originalConsole,
  warn: jest.fn(),
  error: jest.fn()
};