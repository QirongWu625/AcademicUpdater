import unittest
from academic_updater.startup import task_state


class StartupTests(unittest.TestCase):
    def xml(self,arguments,enabled='true'):
        return '<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task"><Settings><Enabled>'+enabled+'</Enabled></Settings><Actions><Exec><Arguments>'+arguments+'</Arguments></Exec></Actions></Task>'

    def test_managed_task_is_enabled_and_owned_by_this_installation(self):
        self.assertEqual(task_state(self.xml('-File "C:\\App\\Start.ps1" -Managed -NoBrowser'),'c:\\app\\Start.ps1'),{'supported':True,'enabled':True,'managed':True})

    def test_disabled_task_is_not_reported_as_enabled(self):
        self.assertFalse(task_state(self.xml('-File "C:\\App\\Start.ps1" -Managed','false'),'C:\\App\\Start.ps1')['enabled'])

    def test_other_installation_is_not_claimed(self):
        self.assertIsNone(task_state(self.xml('-File "C:\\Other\\Start.ps1" -Managed'),'C:\\App\\Start.ps1'))

    def test_legacy_startup_distinguished_from_supervision(self):
        state=task_state(self.xml('-File "C:\\App\\Start.ps1" -NoBrowser'),'C:\\App\\Start.ps1')
        self.assertTrue(state['enabled']);self.assertFalse(state['managed'])


if __name__=='__main__':unittest.main()
