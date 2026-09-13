import '../dashboard/assets/scss/super_admin/index.scss';

const selectAllAccountFeatures = event => {
  const container = event.currentTarget.closest('[data-account-features]');
  const uncheckedFeatures = Array.from(
    container.querySelectorAll('input[type="checkbox"]:not(:checked)')
  );

  uncheckedFeatures.forEach(checkbox => checkbox.click());
};

document.addEventListener('DOMContentLoaded', () => {
  document
    .querySelectorAll('[data-select-all-account-features]')
    .forEach(button =>
      button.addEventListener('click', selectAllAccountFeatures)
    );
});
const initializeAccountSuspensionForm = () => {
  const form = document.querySelector('[data-account-suspension-form]');
  if (!form) return;

  const status = form.querySelector('[data-account-status-select]');
  const fields = form.querySelector('[data-account-suspension-fields]');
  if (!status || !fields) return;

  const category = fields.querySelector('[data-suspension-category]');
  const reason = fields.querySelector('[data-suspension-reason]');
  const controls = [category, reason];
  const originalStatus = form.dataset.originalStatus;
  const hasHistory = form.dataset.hasSuspensionHistory === 'true';

  const updateFields = () => {
    const isSuspended = status.value === 'suspended';
    const hasEnteredDetails = controls.some(
      control => control.value.trim().length > 0
    );
    const detailsRequired =
      isSuspended &&
      (originalStatus === 'active' || hasHistory || hasEnteredDetails);

    fields.classList.toggle('hidden', !isSuspended);
    controls.forEach(control => {
      control.disabled = !isSuspended;
      control.required = detailsRequired;
    });
  };

  status.addEventListener('change', updateFields);
  controls.forEach(control => control.addEventListener('input', updateFields));
  updateFields();
};

document.addEventListener('DOMContentLoaded', initializeAccountSuspensionForm);
