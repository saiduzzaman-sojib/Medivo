/// The roles of the blueprint, plus the administrator who sets the system up.
enum Role {
  pharmacist('Pharmacist', 'Validates stock and approves the plan'),
  purchaser('Purchaser', 'Reviews orders and plans'),
  branchManager('Branch manager', 'Approves transfers and recalls'),
  admin('Administrator', 'Sets up people, branches and medicines');

  const Role(this.label, this.summary);
  final String label;
  final String summary;
}

/// Every protected action in the app.
/// The same list becomes the permission names checked by the database
/// (row level security), so keep the names stable.
enum Permission {
  viewOverview('View overview and forecasts'),
  viewAudit('View the audit log'),
  importData('Import sales and batches'),
  addBatch('Add a batch'),
  validateStock('Validate stock counts'),
  runForecast('Run a forecast job'),
  manualForecast('Approve a manual forecast'),
  reviewPlan('Submit a plan review'),
  approvePlan('Approve and lock the plan'),
  approveTransfer('Approve or reject transfers'),
  approveRecall('Approve a recall'),
  recordOutcome('Record cycle outcomes'),
  managePeople('Add people and change their role or branches'),
  manageBranches('Add and rename branches'),
  manageMedicines('Add and edit medicines');

  const Permission(this.label);
  final String label;
}