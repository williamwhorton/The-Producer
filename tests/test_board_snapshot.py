import unittest
from unittest.mock import patch
from tools import board_snapshot as board


class BoardSnapshotTests(unittest.TestCase):
    def test_native_status_and_metadata(self):
        columns = {s: [] for s in board.STATUSES}
        columns["Ready"] = [44]
        issue = dict(number=44, title="Example", state="open", type={"name":"Feature"},
                     labels=[{"name":"agent:developer"}], assignees=[])
        field = dict(issue_field_name="Priority", data_type="single_select",
                     single_select_option={"name":"High"})
        with patch.object(board.reader, "project_issues", return_value=("Project","url",columns)), \
             patch.object(board.reader, "ready_issue", return_value=(issue,[field],[])):
            result = board.snapshot(2)
        self.assertEqual(result["columns"]["Ready"], 1)
        self.assertEqual(result["issues"][0]["status"], "Ready")
        self.assertEqual(result["issues"][0]["priority"], ("High",))
        self.assertTrue(result["issues"][0]["developer"])
        self.assertEqual(result["schema"], 2)
        self.assertIn("unmigrated or invalid assignment", result["issues"][0]["assignment_exclusion"])

    def test_board_change_fails(self):
        a = {s: [] for s in board.STATUSES}
        b = dict(a, Ready=[44])
        with patch.object(board.reader, "project_issues", side_effect=[("P","url",a),("P","url",b)]):
            with self.assertRaises(board.reader.ReadError):
                board.snapshot(2)

    def test_duplicate_fails(self):
        columns = {s: [] for s in board.STATUSES}
        columns["Ready"] = columns["Backlog"] = [44]
        issue = dict(number=44, title="Example", state="open", type=None, labels=[], assignees=[])
        with patch.object(board.reader, "project_issues", return_value=("P","url",columns)), \
             patch.object(board.reader, "ready_issue", return_value=(issue,[],[])):
            with self.assertRaises(board.reader.ReadError):
                board.snapshot(2)
