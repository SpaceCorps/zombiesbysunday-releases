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
        self.m={'schema_version':2,'version':'0.1.0','provenance_sha256':'a'*64,
          'installer':{'filename':self.name,'sha256':v.digest(self.binary),'bytes':self.binary.stat().st_size},
          'checks':dict.fromkeys(v.CHECKS,True)}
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
    def test_private_large_installer_metadata_no_binary(self):
        self.binary.unlink();self.m['installer']['bytes']=4*1024**3
        self.assertEqual(v.validate(self.root,'v0.1.0',self.write(),metadata_only=True),self.name)
        self.m['installer']['bytes']=5*1024**3+1
        with self.assertRaises(ValueError):v.validate(self.root,'v0.1.0',self.write(),metadata_only=True)
    def test_metadata_only_rejects_binary(self):
        with self.assertRaises(ValueError):
            v.validate(self.root,'v0.1.0',self.write(),metadata_only=True)
    def test_wrong_digest(self):
        self.write();self.reject(digest='b'*64)
    def test_wrong_binary(self):
        approved=self.write();self.binary.write_bytes(b'changed');self.reject(digest=approved)
    def test_bad_tag(self):
        self.reject(tag='../v0.1.0')
    def test_bad_provenance(self):
        self.m['provenance_sha256']='main';self.reject()
    def test_private_source_id_forbidden(self):
        self.m['source_sha']='a'*40;self.reject()
    def test_private_art_id_forbidden(self):
        self.m['art_sha']='b'*40;self.reject()
    def test_previous_schema_rejected(self):
        self.m['schema_version']=1;self.reject()
    def test_each_gate_required_and_true(self):
        for gate in v.CHECKS:
            with self.subTest(gate=gate):
                self.m['checks'][gate]=False;self.reject();self.m['checks'][gate]=1;self.reject();del self.m['checks'][gate];self.reject();self.m['checks'][gate]=True
    def test_schema_parity(self):
        schema=json.loads((Path(__file__).parents[1]/'release-manifest.schema.json').read_text(encoding='utf-8'));self.assertEqual(set(schema['properties']['checks']['required']),v.CHECKS);self.assertEqual(set(schema['required']),set(self.m))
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
