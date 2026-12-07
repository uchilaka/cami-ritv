import { initializeModal } from '@/utils/modals';

const renderFrame = (modalAttributes = '') => {
  document.body.innerHTML = `
    <turbo-frame id="test-frame" src="/records/1">
      <div id="test-modal" class="flowbite-modal hidden" ${modalAttributes}>
        <button type="button" data-modal-dismiss>Close</button>
      </div>
    </turbo-frame>
  `;
  return {
    frame: document.getElementById('test-frame') as HTMLElement,
    modalEl: document.getElementById('test-modal') as HTMLDivElement,
  };
};

describe('initializeModal', () => {
  afterEach(() => {
    document.body.innerHTML = '';
  });

  it('hides the modal when a [data-modal-dismiss] button is clicked', () => {
    const { modalEl } = renderFrame();
    const modal = initializeModal(modalEl);
    modal.show();
    expect(modal.isVisible()).toBe(true);

    modalEl.querySelector<HTMLButtonElement>('[data-modal-dismiss]')!.click();

    expect(modal.isVisible()).toBe(false);
  });

  it('resets the enclosing turbo-frame on hide when opted in', () => {
    const { frame, modalEl } = renderFrame('data-modal-reset-frame="true"');
    const modal = initializeModal(modalEl);
    modal.show();

    modal.hide();

    expect(frame.hasAttribute('src')).toBe(false);
    expect(frame.children).toHaveLength(0);
  });

  it('leaves the enclosing turbo-frame alone on hide by default', () => {
    const { frame, modalEl } = renderFrame();
    const modal = initializeModal(modalEl);
    modal.show();

    modal.hide();

    expect(frame.getAttribute('src')).toBe('/records/1');
    expect(frame.querySelector('#test-modal')).not.toBeNull();
  });
});
