"""Guards against dependency versions that break pairing.

srptools 2.0 made SRPClientSession's private key keyword-only, which pyatv
0.18 doesn't expect: every PIN then fails with a TypeError wrapped as
"Pairing failed".
"""

from pyatv.auth.hap_srp import SRPAuthHandler


def test_pairing_srp_step_accepts_a_pin():
    handler = SRPAuthHandler()
    handler.initialize()
    handler.step1(1234)  # raised TypeError with srptools 2.0
