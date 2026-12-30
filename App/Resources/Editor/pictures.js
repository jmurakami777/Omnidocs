// A picture with a handle to change its size.
import { NodeSelection } from "prosemirror-state";

const SMALLEST = 12;
const PIXELS = 4 / 3;

export class PictureLook {
  constructor(node, view, getPosition) {
    this.node = node;
    this.view = view;
    this.getPosition = getPosition;
    this.dom = document.createElement("span");
    this.dom.className = "picture";
    this.image = this.dom.appendChild(document.createElement("img"));
    this.image.draggable = false;
    // Some kinds of pictures can only be drawn by Office. They stay in the file.
    this.image.addEventListener("error", () => this.dom.classList.add("missing"));
    this.handle = this.dom.appendChild(document.createElement("span"));
    this.handle.className = "handle";
    this.handle.addEventListener("pointerdown", (event) => this.resize(event));
    this.show(node);
  }

  show({ attrs }) {
    const source = "media?" + encodeURIComponent(attrs.media);
    if (this.image.getAttribute("src") !== source) this.image.src = source;
    this.image.alt = attrs.label;
    this.setSize(attrs.width, attrs.height);
  }

  setSize(width, height) {
    this.image.style.width = `${width}pt`;
    this.image.style.aspectRatio = `${width} / ${height || 1}`;
  }

  update(node) {
    if (node.type !== this.node.type) return false;
    this.node = node;
    this.show(node);
    return true;
  }

  selectNode() {
    this.dom.classList.add("selected");
  }

  deselectNode() {
    this.dom.classList.remove("selected");
  }

  resize(event) {
    if (!this.view.editable) return;
    event.preventDefault();
    this.handle.setPointerCapture(event.pointerId);
    const start = event.clientX, { width, height } = this.node.attrs, ratio = height / width;
    // The page can be smaller than the picture.
    const shown = this.image.getBoundingClientRect().width / PIXELS;
    let wanted = width;
    const move = ({ clientX }) => {
      wanted = Math.max(SMALLEST, Math.round(shown + (clientX - start) / PIXELS));
      this.setSize(wanted, wanted * ratio);
    };
    const stop = ({ type }) => {
      this.handle.removeEventListener("pointermove", move);
      this.handle.removeEventListener("pointerup", stop);
      this.handle.removeEventListener("pointercancel", stop);
      const position = this.getPosition();
      if (type === "pointercancel" || wanted === width || position === undefined) return this.setSize(width, height);
      const attrs = { ...this.node.attrs, width: wanted, height: Math.round(wanted * ratio * 100) / 100 };
      const transaction = this.view.state.tr.setNodeMarkup(position, null, attrs);
      this.view.dispatch(transaction.setSelection(NodeSelection.create(transaction.doc, position)));
    };
    this.handle.addEventListener("pointermove", move);
    this.handle.addEventListener("pointerup", stop);
    this.handle.addEventListener("pointercancel", stop);
  }

  stopEvent(event) {
    return event.target === this.handle;
  }

  ignoreMutation() {
    return true;
  }
}
