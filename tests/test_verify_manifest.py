import hashlib
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest

spec=importlib.util.spec_from_file_location('verifier',Path(__file__).parents[1]/'scripts/verify_manifest.py')
v=importlib.util.module_from_spec(spec); spec.loader.exec_module(v)

class Candidate(unittest.TestCase):
    def setUp(self):
        self.temp=tempfile.TemporaryDirectory()
        self.root=Path(self.temp.name)
        self.name='zombiesbysunday-windows-x64.exe'
        self.binary=self.root/self.name
        self.binary.write_bytes(b'fake fixture, not a game or executable')
        self.m={'schema_version':1,'version':'0.1.0','source_sha':'a'*40,
          'installer':{'filename':self.name,'sha256':v.digest(self.binary),'bytes':self.binary.stat().st_size},
          'checks':dict.fromkeys(['windows_sdk','native_tests','standalone_install','standalone_launch'],True)}
    def tearDown(self):
        self.temp.cleanup()
    def write(self):
        p=self.root/'release-manifest.json';p.write_text(json.dumps(self.m),encoding='utf-8');return v.digest(p)
    def reject(self,tag='v0.1.0',digest=None):
        with self.assertRaises((ValueError,TypeError,KeyError,OSError)):
            v.validate(self.root,tag,digest if digest is not None else self.write())
    def test_valid(self):
        self.assertEqual(v.validate(self.root,'v0.1.0',self.write()),self.name)
    def test_metadata_only_with_no_binary(self):
        approved=self.write();self.binary.unlink()
        self.assertEqual(v.validate(self.root,'v0.1.0',approved,metadata_only=True),self.name)
    def test_metadata_only_rejects_binary(self):
        with self.assertRaises(ValueError):
            v.validate(self.root,'v0.1.0',self.write(),metadata_only=True)
    def test_wrong_digest(self):
        self.write();self.reject(digest='b'*64)
    def test_wrong_binary(self):
        approved=self.write();self.binary.write_bytes(b'changed');self.reject(digest=approved)
    def test_bad_tag(self):
        self.reject(tag='../v0.1.0')
    def test_bad_source(self):
        self.m['source_sha']='main';self.reject()
    def test_no_test_gate(self):
        self.m['checks']['windows_sdk']=False;self.reject()
    def test_extra_file(self):
        (self.root/'debug.pdb').write_bytes(b'fixture');self.reject()
    def test_traversal(self):
        self.m['installer']['filename']='../release.exe';self.reject()
    def test_fake_boolean_size(self):
        self.m['installer']['bytes']=True;self.reject()
    def test_extra_manifest_field(self):
        self.m['source_token']='nothing';self.reject()
    def test_duplicate_keys(self):
        p=self.root/'release-manifest.json';p.write_text('{"schema_version":1,"schema_version":1}',encoding='utf-8');self.reject(digest=v.digest(p))

if __name__=='__main__':
    unittest.main()
