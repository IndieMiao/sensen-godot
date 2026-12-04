extends RefCounted
## The public key resource pack manifests are signed with (SEN-C-425). RSA 3072, PKCS#1 v1.5 over SHA-256, the scheme
## tools/android/resource_packs.py signs with (SEN-C-424 §4). The private key is a managed file the operator opened
## (SEN-H-215, C-425#7); it is in no repository and no agent can read it.
## FINGERPRINT: SHA-256 of the key's DER, as resource_packs.fingerprint() computes it (tests check both agree).

const PEM := """-----BEGIN PUBLIC KEY-----
MIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEA6YXnYaVBT2q89JCV7yuH
zOzz+9PoHwPHDsj6YW4nTeMAxZGVfE99En809G62uCtRH1wdrH0TznC8aVE8KFiG
PcBbywNZnOxRC9NmTBVDp/ISgMYMDYaxxS74BIsue/nSMr9Jgdj2bHIhJujnXHTi
LQZ62sTGow9jXzY1pvQnUR6mSU1XHA5oW//FHLbiyDWxHBNfYFH1uK4mHpitwGiQ
YGyjDAwqXayLuGaagKLopwnxZNXhQ6eFt5iyRH6IRxeV0Cghx5UYBZzxwQeuP3UJ
TF+OBVvVT9fHwLp8FaL+e8yscejBVdM+pyZXK6jP++L3xSrCYmXyVahwhtRa3sdo
4rjQ4CUw73posJDqN/Wj9TPH2EzIRU1JKuhhBuBBfWG9iCqyZYwvt8gxkyRb/IZK
LVdMKbF/Q1Jt96j90T3ZbfEGIoqZG6Ep/lTdz5M38LOx56wt6QjYQYqLGx6a/5TG
33FiVzwv5ES+CRrCyj9MUjkWwt5115HfICc0cMEFao3xAgMBAAE=
-----END PUBLIC KEY-----
"""

const FINGERPRINT := "f31976aa90f69439619106f9bd774bf7ec8440aa1acca6b92ed8e6506a59992d"

## SHA-256 (hex) of a PEM public key's DER body.
static func fingerprint(pem: String) -> String:
	var body := ""
	for line in pem.split("\n"):
		var l := line.strip_edges()
		if l.is_empty() or l.begins_with("-----"): continue
		body += l
	var der := Marshalls.base64_to_raw(body)
	if der.is_empty(): return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(der)
	return ctx.finish().hex_encode()
